import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/budget/safe_to_spend.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

void main() {
  // Monday 26 October 2026: six days left, today included.
  final monday = CalendarDate(2026, 10, 26);

  test('a paybill of 1,000 with a 23 fee takes 1,023 off the budget', () {
    final paybill = entry(
      at: eat(2026, 10, 10),
      amount: kes(1000),
      kind: TransactionKind.paybill,
      fee: kes(23),
      categoryId: 1,
      categoryType: CategoryType.expense,
      isDailySpending: true,
    );
    expect(dayToDaySpendOf(paybill), kes(1023));
    final result = SafeToSpend.calculate(
      budgetMinor: kes(30000),
      entries: [paybill],
      today: monday,
    );
    expect(result.spentBeforeTodayMinor, kes(1023));
    expect(result.leftThisMonthMinor, kes(28977));
    expect(result.weekdayLimitMinor, kes(28977) ~/ 6);
  });

  test('a refund gives back its amount only, never a fee', () {
    final refund = entry(
      at: eat(2026, 10, 11),
      amount: kes(400),
      direction: TransactionDirection.inflow,
      kind: TransactionKind.reversal,
      fee: kes(10),
      categoryId: 1,
      categoryType: CategoryType.expense,
      isDailySpending: true,
    );
    expect(dayToDaySpendOf(refund), -kes(400));
  });

  test('fees on money that is not day-to-day do not count', () {
    final rent = entry(
      at: eat(2026, 10, 10),
      amount: kes(20000),
      kind: TransactionKind.paybill,
      fee: kes(108),
      categoryId: 2,
      categoryType: CategoryType.expense,
    );
    expect(dayToDaySpendOf(rent), 0);
  });
}
