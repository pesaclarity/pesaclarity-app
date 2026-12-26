// Audit N03: why Personal income changed after version 66, and the money
// in that now waits for review.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/income_reclassification.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

void main() {
  final salary = inflow(
    at: eat(2026, 11, 25),
    amount: kes(100000),
    kind: TransactionKind.bank,
    categoryId: 1,
    categoryType: CategoryType.income,
    inPersonalSpace: true,
  );
  final bankLoan = inflow(
    at: eat(2026, 11, 10),
    amount: kes(15000),
    kind: TransactionKind.bank,
    inPersonalSpace: true,
  );
  final fromNamedFriend = inflow(
    at: eat(2026, 10, 3),
    amount: kes(2000),
    payeeId: 7,
    inPersonalSpace: true,
  );
  final fromUnnamed = inflow(
    at: eat(2026, 10, 4),
    amount: kes(3000),
    inPersonalSpace: true,
  );

  test('per month: income before and after, nothing rewritten', () {
    final r = IncomeReclassification.of([
      salary,
      bankLoan,
      fromNamedFriend,
      fromUnnamed,
    ]);
    expect(r.months, hasLength(2));
    final october = r.months.first;
    expect(october.month, YearMonth(2026, 10));
    expect(october.beforeMinor, kes(2000));
    expect(october.afterMinor, 0);
    expect(october.waitingCount, 1);
    final november = r.months.last;
    expect(november.beforeMinor, kes(115000));
    expect(november.afterMinor, kes(100000));
    expect(november.changeMinor, kes(15000));
    expect(r.totalChangeMinor, kes(17000));
  });

  test('the review queue lists what moved, newest first', () {
    final r = IncomeReclassification.of([
      fromNamedFriend,
      salary,
      bankLoan,
      fromUnnamed,
    ]);
    expect(r.reviewQueue, [bankLoan, fromNamedFriend]);
  });

  test('a business space: unfiled money in waits too', () {
    // Owner's decision (26 December 2026, D15): money in nobody filed waits in
    // Not yet sorted in every space:
    // nothing changed here before.
    final sale = inflow(
      at: eat(2026, 11, 2),
      amount: kes(5000),
      kind: TransactionKind.bank,
    );
    final r = IncomeReclassification.of([sale]);
    expect(r.reviewQueue, [sale]);
    expect(r.months.single.beforeMinor, kes(5000));
    expect(r.months.single.afterMinor, 0);
  });

  test('other currencies are left out', () {
    final usd = inflow(
      at: eat(2026, 11, 2),
      amount: 5000,
      kind: TransactionKind.bank,
      currency: 'USD',
      inPersonalSpace: true,
    );
    expect(IncomeReclassification.of([usd]).months, isEmpty);
  });
}
