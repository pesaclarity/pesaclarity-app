import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/budget/usual_spending_safe.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

LedgerEntry food(DateTime at, int amount) => entry(
  at: at,
  amount: amount,
  categoryId: 1,
  categoryType: CategoryType.expense,
  isDailySpending: true,
);

/// Safe to spend with no day-to-day budget (owner's decision, 25 and 26
/// December 2026), worked by hand.
void main() {
  final today = CalendarDate(2026, 12, 26);
  DateTime at(int daysBack) => DateTime(2026, 12, 26 - daysBack, 12);

  // KES 1,200 every day for the 30 days before today.
  final month = [for (var d = 1; d <= 30; d++) food(at(d), 120000)];

  UsualSpendingSafe? safe(
    List<LedgerEntry> entries, {
    int? onHand = 5000000,
    int bills = 0,
  }) => UsualSpendingSafe.calculate(
    entries: entries,
    today: today,
    onHandMinor: onHand,
    billsMinor: bills,
  );

  test('30 days averaging 1,200, with 50,000 on hand: 1,200 today', () {
    final s = safe(month)!;
    expect(s.days, 30);
    expect(s.usualDayMinor, 120000);
    expect(s.capped, isFalse);
    expect(s.leftTodayMinor, 120000);
  });

  test('800 on hand: held to 800', () {
    final s = safe(month, onHand: 80000)!;
    expect(s.capped, isTrue);
    expect(s.leftTodayMinor, 80000);
  });

  // Bills due before the next money are set aside first (audit SB-1).
  test('19,000 on hand, Rent 18,000 due: held to 1,000, not 1,200', () {
    final s = safe(month, onHand: 1900000, bills: 1800000)!;
    expect(s.freeMinor, 100000);
    expect(s.capped, isTrue);
    expect(s.dayMinor, 100000);
    expect(s.leftTodayMinor, 100000);
  });

  test('bills leave more than a usual day: still 1,200', () {
    final s = safe(month, bills: 1800000)!;
    expect(s.freeMinor, 3200000);
    expect(s.capped, isFalse);
    expect(s.leftTodayMinor, 120000);
  });

  test('bills take more than On hand: 0 today, never below', () {
    final s = safe(month, onHand: 1000000, bills: 1800000)!;
    expect(s.freeMinor, 0);
    expect(s.belowZero, isFalse);
    expect(s.leftTodayMinor, 0);
  });

  test('500 spent today: 700 left', () {
    final s = safe([...month, food(DateTime(2026, 12, 26, 9), 50000)])!;
    expect(s.spentTodayMinor, 50000);
    expect(s.leftTodayMinor, 70000);
  });

  test('more spent today than a usual day: 0, never below', () {
    final s = safe([...month, food(DateTime(2026, 12, 26, 9), 200000)])!;
    expect(s.leftTodayMinor, 0);
  });

  test('days with no spending count as zero', () {
    // 1,200 on 15 of the 30 days: 18,000 over 30 days is 600.
    final s = safe([
      for (var d = 1; d <= 30; d += 2) food(at(d), 120000),
      food(at(30), 0),
    ])!;
    expect(s.days, 30);
    expect(s.usualDayMinor, 60000);
  });

  test('5 days of history: no figure', () {
    expect(safe([for (var d = 1; d <= 5; d++) food(at(d), 120000)]), isNull);
  });

  test('10 days of history: worked over those 10 days', () {
    final s = safe([for (var d = 1; d <= 10; d++) food(at(d), 120000)])!;
    expect(s.days, 10);
    expect(s.usualDayMinor, 120000);
  });

  test('balance unknown: no figure', () {
    expect(safe(month, onHand: null), isNull);
  });

  test('On hand below zero: below zero, nothing left today', () {
    final s = safe(month, onHand: -10000)!;
    expect(s.belowZero, isTrue);
    expect(s.leftTodayMinor, 0);
  });

  test('own transfers and other non-day-to-day money leave it out', () {
    final s = safe([
      ...month,
      for (var d = 1; d <= 30; d++)
        entry(at: at(d), amount: 999900, transferPairId: d),
    ])!;
    expect(s.usualDayMinor, 120000);
  });
}
