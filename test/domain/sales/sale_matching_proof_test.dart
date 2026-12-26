// DB-19, owner decision (23 Dec 2026): a business record matches a payment
// message on its own only on proof: the receipt code, or the payer's or
// payee's phone (else name) being the record's customer or supplier, with
// the exact amount, inside the time window, and exactly one such message.
// Amount and time alone are a suggestion. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/sales/sale_matching.dart';

import '../fixtures.dart';

void main() {
  const mpesa = 7;
  const sales = 50;
  const loans = 3;
  const types = {mpesa: AccountType.mpesa};
  final at = eat(2026, 11, 5, 14);

  WaitingPayment sale(
    int id, {
    int minutes = 0,
    String? party,
    String? phone,
    String? note,
  }) => WaitingPayment(
    id: id,
    kind: WaitingKind.sale,
    method: SalePaymentMethod.mpesa,
    amountMinor: 50000,
    currency: 'KES',
    at: at.add(Duration(minutes: minutes)),
    categoryId: sales,
    party: party,
    phone: phone,
    note: note,
  );

  LedgerEntry message(
    int id, {
    int minutes = 1,
    int amount = 50000,
    String? name,
    String? phone,
    String? code,
    int? categoryId,
    bool auto = false,
  }) => LedgerEntry(
    id: id,
    accountId: mpesa,
    occurredAt: at.add(Duration(minutes: minutes)),
    amountMinor: amount,
    direction: TransactionDirection.inflow,
    kind: TransactionKind.received,
    counterpartyName: name,
    counterpartyKind: phone == null ? null : PayeeIdentifierKind.phone,
    counterpartyValue: phone,
    receiptNo: code,
    categoryId: categoryId,
    categoryIsAuto: auto,
  );

  Map<int, int> match(List<WaitingPayment> w, List<LedgerEntry> e) => {
    for (final MapEntry(:key, :value) in matchWaitingPayments(
      w,
      e,
      accountTypes: types,
      linked: const {},
    ).entries)
      key.id: value,
  };

  test('two 500 sales in one hour, different customers: each message goes '
      'to its sale by number', () {
    final wanjiku = sale(1, party: 'Wanjiku', phone: '+254712345678');
    final kamau = sale(2, minutes: 20, party: 'Kamau', phone: '0733111222');
    // Kamau's message comes first and nearer Wanjiku's sale; the numbers,
    // masked as M-Pesa prints them, decide. Neither message has a name
    // that matches.
    final fromKamau = message(10, minutes: 2, phone: '0733***222', name: 'JK');
    final fromWanjiku = message(11, minutes: 25, phone: '0712***678');
    expect(match([wanjiku, kamau], [fromKamau, fromWanjiku]), {1: 11, 2: 10});
  });

  test('by name when there is no number: every word of the customer\'s '
      'name on the message', () {
    expect(
      match(
        [sale(1, party: 'Grace Wambui')],
        [message(10, name: 'GRACE WAMBUI NJERI')],
      ),
      {1: 10},
    );
    expect(
      match([sale(1, party: 'Grace Wambui')], [message(10, name: 'GRACE O')]),
      isEmpty,
    );
  });

  test('a number that disagrees is not matched on the name', () {
    expect(
      match(
        [sale(1, party: 'Grace', phone: '0712345678')],
        [message(10, name: 'GRACE', phone: '0799***000')],
      ),
      isEmpty,
    );
  });

  test('no customer: never matched, only suggested', () {
    final w = sale(1);
    final m = message(10, name: 'GRACE WAMBUI');
    expect(match([w], [m]), isEmpty);
    expect(paymentCandidates(w, [m], accountTypes: types, linked: const {}), [
      m,
    ]);
  });

  test('a receipt code in the note matches, whoever paid', () {
    expect(
      match(
        [sale(1, note: 'Avocados, code tkl4abc9xz')],
        [message(10, code: 'TKL4ABC9XZ'), message(11, code: 'TKL4ABC9XY')],
      ),
      {1: 10},
    );
  });

  test('two messages with the same proof: suggestions, not a match', () {
    final w = sale(1, party: 'Grace');
    final both = [
      message(10, name: 'GRACE W'),
      message(11, minutes: 30, name: 'GRACE W'),
    ];
    expect(match([w], both), isEmpty);
    expect(
      paymentCandidates(w, both, accountTypes: types, linked: const {}),
      both,
    );
  });

  test('proof still needs the exact amount, the window and the category', () {
    final w = sale(1, party: 'Grace');
    expect(match([w], [message(10, name: 'GRACE', amount: 50001)]), isEmpty);
    expect(
      match([w], [message(10, name: 'GRACE', minutes: 3 * 60 + 1)]),
      isEmpty,
    );
    // Read by the categoriser as a loan repayment: not this sale.
    expect(
      match([w], [message(10, name: 'GRACE', categoryId: loans, auto: true)]),
      isEmpty,
    );
  });
}
