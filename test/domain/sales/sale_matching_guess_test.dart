// DB-19 (business, partial): a message the categoriser reads as something
// other than the record's category is never matched to the record on
// amount and time; at most it is a suggestion. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/sales/sale_matching.dart';

import '../fixtures.dart';

void main() {
  const mpesa = 7;
  const sales = 50;
  const loans = 3;
  final soldAt = eat(2026, 11, 5, 14, 40);
  final sale = WaitingPayment(
    id: 1,
    kind: WaitingKind.sale,
    method: SalePaymentMethod.mpesa,
    amountMinor: 18000,
    currency: 'KES',
    at: soldAt,
    categoryId: sales,
  );

  LedgerEntry message({int? categoryId, bool auto = false}) => LedgerEntry(
    id: 100,
    accountId: mpesa,
    occurredAt: soldAt.add(const Duration(minutes: 1)),
    amountMinor: 18000,
    direction: TransactionDirection.inflow,
    kind: TransactionKind.received,
    categoryId: categoryId,
    categoryIsAuto: auto,
  );

  Map<WaitingPayment, int> match(LedgerEntry e) => matchWaitingPayments(
    [sale],
    [e],
    accountTypes: const {mpesa: AccountType.mpesa},
    linked: const {},
  );

  test('a 180 receipt the app reads as a loan repayment does not pay a '
      '180 sale', () {
    expect(match(message(categoryId: loans, auto: true)), isEmpty);
  });

  test('read as Sales, or filed as Sales by the person, it does', () {
    expect(match(message(categoryId: sales, auto: true)), {sale: 100});
    expect(match(message(categoryId: sales)), {sale: 100});
  });
}
