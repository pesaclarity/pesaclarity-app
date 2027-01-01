// A split payment in the year story: one transaction, its parts counted in
// their own categories. Made-up names and amounts.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/split/split_payment.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../helpers/wrap_ledger.dart';

void main() {
  test('a split payment counts once, its family part as family', () {
    final payment = LedgerEntry(
      id: 1,
      accountId: 1,
      occurredAt: DateTime.utc(2026, 3, 1, 9),
      amountMinor: 1000000,
      direction: TransactionDirection.outflow,
      kind: TransactionKind.sent,
      counterpartyName: 'Sample Relative',
      categoryId: 1,
      categoryType: CategoryType.expense,
    );
    PartCategory category(int id) => (
      categoryId: id,
      subcategoryId: null,
      type: CategoryType.expense,
      isDailySpending: false,
      isLoanInterest: false,
    );
    final parts = splitIntoParts(
      [payment],
      {
        1: [
          TransactionPart(amountMinor: 600000, categoryId: 1),
          TransactionPart(amountMinor: 400000, categoryId: 2),
        ],
      },
      category,
    );
    final figures = wrapFigures(
      [payment],
      parts: parts,
      from: CalendarDate(2026, 1, 1),
      to: CalendarDate(2027, 1, 1),
      categoryKeys: const {1: 'groceries', 2: 'family_support'},
    );
    expect(figures.transactions, 1);
    // Money out is the whole payment, as Home counts it: 10,000.
    expect(figures.moneyOutMinor, 1000000);
    // Its family part, 4,000 of 10,000.
    expect(figures.pattern.familyShare, closeTo(0.4, 0.001));
  });
}
