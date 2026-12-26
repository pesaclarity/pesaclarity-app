import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/debts/fuliza_tracker.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../helpers/fuliza_rules.dart';
import '../fixtures.dart';

void main() {
  final entries = [
    // Drawn late on 30 October, repaid on 2 November.
    entry(
      at: eat(2026, 10, 30, 23),
      amount: kes(500),
      kind: TransactionKind.fulizaDraw,
    ),
    entry(
      at: eat(2026, 11, 2, 9),
      amount: kes(510),
      kind: TransactionKind.fulizaRepayment,
      // A full repayment's message says nothing is left.
      owedAfter: 0,
    ),
    // Drawn and repaid the same day.
    entry(
      at: eat(2026, 11, 10, 8),
      amount: kes(100),
      kind: TransactionKind.fulizaDraw,
    ),
    entry(
      at: eat(2026, 11, 10, 18),
      amount: kes(101),
      kind: TransactionKind.fulizaRepayment,
      // A full repayment's message says nothing is left.
      owedAfter: 0,
    ),
    // Two draws, cleared on 8 December.
    entry(
      at: eat(2026, 12, 1, 7),
      amount: kes(200),
      kind: TransactionKind.fulizaDraw,
    ),
    entry(
      at: eat(2026, 12, 5, 7),
      amount: kes(300),
      kind: TransactionKind.fulizaDraw,
    ),
    entry(
      at: eat(2026, 12, 8, 7),
      amount: kes(506),
      kind: TransactionKind.fulizaRepayment,
      // A full repayment's message says nothing is left.
      owedAfter: 0,
    ),
    // Still owed at the end.
    entry(
      at: eat(2026, 12, 20, 7),
      amount: kes(50),
      kind: TransactionKind.fulizaDraw,
    ),
    // Not Fuliza.
    entry(at: eat(2026, 12, 21, 7), amount: kes(999)),
  ];

  test('counts days overdrawn across month boundaries', () {
    final tracker = FulizaTracker.of(entries, asOf: CalendarDate(2026, 12, 31));
    expect(tracker.daysOverdrawnIn(YearMonth(2026, 10)), 2);
    expect(tracker.daysOverdrawnIn(YearMonth(2026, 11)), 3);
    expect(tracker.daysOverdrawnIn(YearMonth(2026, 12)), 8 + 12);
    expect(tracker.outstandingMinor, kes(50));
  });

  test('without asOf, owing stops at the last entry', () {
    final tracker = FulizaTracker.of(entries);
    expect(tracker.daysOverdrawnIn(YearMonth(2026, 12)), 8 + 1);
  });

  test('reports draws and fees from the Fuliza ledger', () {
    final months = FulizaTracker.of(
      entries,
      asOf: CalendarDate(2026, 12, 31),
    ).months(YearMonth(2026, 10), YearMonth(2026, 12));

    expect(months.map((m) => m.month), [
      YearMonth(2026, 10),
      YearMonth(2026, 11),
      YearMonth(2026, 12),
    ]);
    expect(months.map((m) => m.usage.drawsMinor), [
      kes(500),
      kes(100),
      kes(550),
    ]);
    expect(months.map((m) => m.usage.drawCount), [1, 1, 3]);
    // Encoded the defect (D2, D8): this read 0, 11 and 6 of fees, what the
    // repayments paid beyond the draws, as daily charges by an unverified
    // 1%-a-day rule.
    // Owner decision (23 Dec 2026, D2/D8): under Safaricom's tariff, 500
    // owed from 30 Oct has 31 Oct, 1 and 2 Nov free, so the 10 stays
    // unexplained; the 100 repaid the same day holds no day; from 1 Dec,
    // 2-4 Dec are free and 5-8 Dec allow 3.00 a day, so the 6 is fees.
    expect(months.map((m) => m.usage.feesMinor), [0, 0, kes(6)]);
    expect(months.map((m) => m.daysOverdrawn), [2, 3, 20]);
  });

  test('under a verified price list, the charges the journal posts', () {
    final months = FulizaTracker.of(
      entries,
      asOf: CalendarDate(2026, 12, 31),
      rules: verifiedTestRules,
    ).months(YearMonth(2026, 10), YearMonth(2026, 12));
    // 10 on the 500 repaid on 2 Nov, each day's on the day it accrued
    // (audit D6): 3.33 on 31 Oct, 3.33 on 1 Nov and 3.34 on 2 Nov. 1 on
    // the 100 repaid on 10 Nov. 6 on the 500 repaid on 8 Dec, over the
    // days since 1 Dec, never on the days in November nothing was owed.
    expect(months.map((m) => m.usage.feesMinor), [333, 334 + 333 + 100, 600]);
  });

  test('flags climbing use: more days overdrawn and more drawn', () {
    final tracker = FulizaTracker.of(entries, asOf: CalendarDate(2026, 12, 31));
    expect(tracker.month(YearMonth(2026, 10)).isClimbing, isTrue);
    expect(
      tracker.month(YearMonth(2026, 11)).isClimbing,
      isFalse,
      reason: 'more days, but less drawn',
    );
    expect(tracker.month(YearMonth(2026, 12)).isClimbing, isTrue);
    expect(tracker.month(YearMonth(2027, 1)).isClimbing, isFalse);
  });

  test('no Fuliza means nothing to track', () {
    final tracker = FulizaTracker.of([
      entry(at: eat(2026, 11, 1), amount: 100),
    ]);
    final month = tracker.month(YearMonth(2026, 11));
    expect(month.daysOverdrawn, 0);
    expect(month.usage.drawsMinor, 0);
    expect(month.isClimbing, isFalse);
  });
}
