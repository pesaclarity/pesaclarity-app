import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/budget/safe_to_spend.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

/// Audit SB-1 and SB-3: the monthly Safe to spend sets the bills still to
/// pay aside from On hand, and Home's "about so much a day" follows the
/// same cap. Expected values are worked out by hand.
void main() {
  // Monday 14 December 2026: 18 days left in the month, today included
  // (12 weekdays, 6 weekend days).
  final monday = CalendarDate(2026, 12, 14);

  test('SB-1: On hand 20,000, Rent 18,000 still to pay, budget left 18,000: '
      '2,000 over 18 days is 111.11 a day', () {
    final s = SafeToSpend.calculate(
      budgetMinor: kes(18000),
      entries: const [],
      today: monday,
      onHandMinor: kes(20000),
      billsMinor: kes(18000),
    );
    expect(s.weekdaysLeft + s.weekendDaysLeft, 18);
    // 200,000 cents / 18 = 11,111 cents, rounded down.
    expect(s.weekdayLimitMinor, 11111);
    expect(s.weekendLimitMinor, 11111);
    expect(s.leftTodayMinor, 11111);
    expect(s.capMinor, kes(2000));
    expect(s.capped, isTrue);
    expect(s.leftToSpreadMinor, kes(2000));
    // The budget itself is not changed by the bills.
    expect(s.leftThisMonthMinor, kes(18000));
  });

  test('SB-1 base: without the bills the same day offered 1,000 a day', () {
    final s = SafeToSpend.calculate(
      budgetMinor: kes(18000),
      entries: const [],
      today: monday,
      onHandMinor: kes(20000),
    );
    expect(s.weekdayLimitMinor, kes(1000));
    expect(s.capped, isFalse);
  });

  test('bills above On hand: nothing to share, not below zero', () {
    final s = SafeToSpend.calculate(
      budgetMinor: kes(18000),
      entries: const [],
      today: monday,
      onHandMinor: kes(5000),
      billsMinor: kes(18000),
    );
    expect(s.weekdayLimitMinor, 0);
    expect(s.leftTodayMinor, 0);
    expect(s.capMinor, 0);
    expect(s.leftToSpreadMinor, 0);
    expect(s.nothingOnHand, isFalse);
  });

  test('bills that leave more than the budget: the budget sets the limit', () {
    final s = SafeToSpend.calculate(
      budgetMinor: kes(18000),
      entries: const [],
      today: monday,
      onHandMinor: kes(60000),
      billsMinor: kes(18000),
    );
    expect(s.weekdayLimitMinor, kes(1000));
    expect(s.capped, isFalse);
    expect(s.leftToSpreadMinor, kes(18000));
  });

  test('SB-3: the spread follows the cap after spending today', () {
    // 3,000 on hand, no bills, budget left 18,000; 500 spent today.
    final s = SafeToSpend.calculate(
      budgetMinor: kes(18000),
      entries: [
        LedgerEntry(
          id: 1,
          accountId: 1,
          occurredAt: eat(2026, 12, 14, 9),
          amountMinor: kes(500),
          direction: TransactionDirection.outflow,
          kind: TransactionKind.till,
          categoryId: 1,
          categoryType: CategoryType.expense,
          isDailySpending: true,
        ),
      ],
      today: monday,
      onHandMinor: kes(3000),
    );
    expect(s.spentTodayMinor, kes(500));
    // Home's caption spread the budget (17,500) before; now what is left
    // of On hand after today's 500: 2,500.
    expect(s.leftThisMonthMinor, kes(17500));
    expect(s.leftToSpreadMinor, kes(2500));
  });
}
