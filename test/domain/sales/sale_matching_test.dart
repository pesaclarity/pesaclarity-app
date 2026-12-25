import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/sales/sale_matching.dart';

import '../fixtures.dart';

void main() {
  const mpesa = 7;
  const bank = 8;
  const cash = 9;
  const sales = 50;
  final types = {
    mpesa: AccountType.mpesa,
    bank: AccountType.bank,
    cash: AccountType.cash,
  };
  final soldAt = eat(2026, 11, 5, 14, 40);

  // Encoded the defect (DB-19): these records and messages named no one,
  // and matched on amount and time alone. Owner decision (23 Dec 2026):
  // a message matches on its receipt code or the customer's phone or name
  // only, so each record here names its customer and each message its
  // payer; what each test checks is otherwise unchanged.
  WaitingPayment waiting(
    int id, {
    int amount = 18000,
    SalePaymentMethod method = SalePaymentMethod.mpesa,
    DateTime? at,
    WaitingKind kind = WaitingKind.sale,
    String party = 'Achieng',
  }) => WaitingPayment(
    id: id,
    kind: kind,
    method: method,
    amountMinor: amount,
    currency: 'KES',
    at: at ?? soldAt,
    categoryId: sales,
    party: party,
  );

  LedgerEntry paid(
    int id, {
    int amount = 18000,
    int accountId = mpesa,
    DateTime? at,
    int? categoryId,
    bool auto = false,
    int? pair,
    bool out = false,
    String from = 'ACHIENG OTIENO',
  }) => LedgerEntry(
    id: id,
    accountId: accountId,
    occurredAt: at ?? soldAt.add(const Duration(minutes: 1)),
    amountMinor: amount,
    direction: out ? TransactionDirection.outflow : TransactionDirection.inflow,
    kind: TransactionKind.received,
    categoryId: categoryId,
    categoryIsAuto: auto,
    transferPairId: pair,
    counterpartyName: from,
  );

  Map<int, int> match(
    List<WaitingPayment> w,
    List<LedgerEntry> e, {
    Set<int> linked = const {},
  }) => {
    for (final MapEntry(:key, :value) in matchWaitingPayments(
      w,
      e,
      accountTypes: types,
      linked: linked,
    ).entries)
      key.id: value,
  };

  test('a payment of the same amount on M-Pesa matches', () {
    expect(match([waiting(1)], [paid(100)]), {1: 100});
  });

  test('a payment that came just before the sale matches too', () {
    expect(
      match(
        [waiting(1)],
        [paid(100, at: soldAt.subtract(const Duration(minutes: 5)))],
      ),
      {1: 100},
    );
  });

  test('another amount, account type or a time too far away does not', () {
    expect(match([waiting(1)], [paid(100, amount: 20000)]), isEmpty);
    expect(match([waiting(1)], [paid(100, accountId: bank)]), isEmpty);
    expect(
      match([waiting(1)], [paid(100, at: soldAt.add(saleMatchWindow * 2))]),
      isEmpty,
    );
    expect(
      match([waiting(1, method: SalePaymentMethod.bank)], [paid(100)]),
      isEmpty,
    );
  });

  test('a bank part matches a bank payment', () {
    expect(
      match(
        [waiting(1, method: SalePaymentMethod.bank)],
        [paid(100, accountId: bank)],
      ),
      {1: 100},
    );
  });

  test('linked payments, transfers and other categories are left alone', () {
    expect(match([waiting(1)], [paid(100)], linked: {100}), isEmpty);
    expect(match([waiting(1)], [paid(100, pair: 5)]), isEmpty);
    expect(match([waiting(1)], [paid(100, categoryId: 3)]), isEmpty);
    // Encoded the defect (DB-19): a categoriser's guess of another
    // category was matched on amount and time; the app reads it as
    // something else, so it is a suggestion only. A guess of Sales, or
    // Sales already, is fine.
    expect(
      match([waiting(1)], [paid(100, categoryId: 3, auto: true)]),
      isEmpty,
    );
    expect(match([waiting(1)], [paid(100, categoryId: sales, auto: true)]), {
      1: 100,
    });
    expect(match([waiting(1)], [paid(100, categoryId: sales)]), {1: 100});
  });

  test('each payment pays one sale, the oldest sale first', () {
    final early = soldAt.subtract(const Duration(minutes: 30));
    // Encoded the defect (DB-19): the closest in time used to decide
    // between two sales of the same amount; now the payer does.
    expect(
      match(
        [waiting(2, party: 'Baraka'), waiting(1, at: early)],
        [
          paid(100, at: soldAt.add(const Duration(minutes: 2)), from: 'BARAKA'),
          paid(101, at: early.add(const Duration(minutes: 1))),
        ],
      ),
      {1: 101, 2: 100},
    );
    expect(match([waiting(1), waiting(2)], [paid(100)]), {1: 100});
  });

  test('money out matches what was bought or paid, money in does not', () {
    expect(
      match([waiting(1, kind: WaitingKind.bought)], [paid(100, out: true)]),
      {1: 100},
    );
    expect(match([waiting(1, kind: WaitingKind.paid)], [paid(100)]), isEmpty);
    expect(match([waiting(1)], [paid(100, out: true)]), isEmpty);
    expect(match([waiting(1, kind: WaitingKind.gotPaid)], [paid(100)]), {
      1: 100,
    });
  });

  test('cash and credit never wait for a message', () {
    expect(accountTypesFor(SalePaymentMethod.cash), isEmpty);
    expect(accountTypesFor(SalePaymentMethod.credit), isEmpty);
  });
}
