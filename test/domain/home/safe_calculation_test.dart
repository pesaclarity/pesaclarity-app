import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/budget/safe_to_spend.dart';
import 'package:pesaclarity/src/domain/budget/until_next_money.dart';
import 'package:pesaclarity/src/domain/home/safe_calculation.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

void main() {
  test('the calculation shows on hand less bills and buffer over the days, '
      'ending on the daily amount Home shows', () {
    final u = UntilNextMoney(
      today: CalendarDate(2026, 12, 16),
      basis: NextMoneyBasis.rhythm,
      onHandMinor: kes(24150),
      billsMinor: kes(6500),
      bufferMinor: kes(1000),
      days: 9,
      dailyMinor: kes(1850),
      spentTodayMinor: 0,
    );
    final r = untilNextLines(u);
    expect(
      [for (final l in r.lines) l.label],
      [
        'On hand',
        'Bills before next money (0)',
        'Buffer (10%)',
        'Left until next money',
        'Days',
        'Daily amount',
      ],
    );
    expect(r.lines[3].minor, kes(16650));
    expect(r.lines[4].minor, 9);
    expect(r.lines.last.minor, u.dailyMinor);
    expect(r.note, isNull);
  });

  test('the monthly lines show the cap at On hand less bills (audit SB-1)', () {
    // On hand 20,000, Rent 18,000 still to pay, budget left 18,000.
    final s = SafeToSpend.calculate(
      budgetMinor: kes(18000),
      entries: const [],
      today: CalendarDate(2026, 12, 14),
      onHandMinor: kes(20000),
      billsMinor: kes(18000),
    );
    final lines = monthlyLines(s);
    expect(
      [for (final l in lines) l.label],
      [
        'Budget for the period',
        'Spent before today',
        'Capped at On hand less bills',
        "Today's limit",
        'Spent today',
        'Left today',
      ],
    );
    expect(lines[2].minor, kes(2000));
    expect(lines[3].minor, 11111);
  });

  test('the monthly lines show no cap when the budget sets the limit', () {
    final s = SafeToSpend.calculate(
      budgetMinor: kes(18000),
      entries: const [],
      today: CalendarDate(2026, 12, 14),
      onHandMinor: kes(60000),
      billsMinor: kes(18000),
    );
    expect(
      monthlyLines(s).map((l) => l.label),
      isNot(contains(startsWith('Capped'))),
    );
  });
}
