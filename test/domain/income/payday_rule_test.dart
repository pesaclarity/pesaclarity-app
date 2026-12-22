import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/budget/safe_to_spend.dart';
import 'package:pesaclarity/src/domain/income/payday_rule.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

CalendarDate d(int y, int m, int day) => CalendarDate(y, m, day);

void main() {
  final today = d(2026, 12, 18); // a Friday

  group('a date each month', () {
    test('the 28th, a Saturday moves to the Friday before', () {
      const rule = MonthlyDate(28);
      final p = rule.paydayAt(today, const []);
      expect(p.last, d(2026, 11, 27));
      expect(p.next, d(2026, 12, 28));
      expect(rule.upcoming(today), [
        d(2026, 12, 28),
        d(2027, 1, 28),
        d(2027, 2, 26), // 28 Feb is a Sunday
      ]);
    });

    test('Monday after moves a Saturday on by two days', () {
      const rule = MonthlyDate(28, weekend: WeekendMove.after);
      final p = rule.paydayAt(d(2026, 11, 29), const []);
      expect(p.last, d(2026, 10, 28));
      expect(p.next, d(2026, 11, 30));
    });

    test('a date past the month end is its last day; Last day is 0', () {
      const stay = MonthlyDate(31, weekend: WeekendMove.stay);
      expect(stay.datesFor(YearMonth(2027, 2)), [d(2027, 2, 28)]);
      const lastDay = MonthlyDate(0, weekend: WeekendMove.stay);
      expect(lastDay.datesFor(YearMonth(2026, 11)), [d(2026, 11, 30)]);
    });
  });

  group('a weekday each month', () {
    test('the last Friday', () {
      const rule = MonthlyWeekday(-1, DateTime.friday);
      final p = rule.paydayAt(today, const []);
      expect(p.last, d(2026, 11, 27));
      expect(p.next, d(2026, 12, 25));
    });

    test('the first Monday', () {
      const rule = MonthlyWeekday(1, DateTime.monday);
      expect(rule.datesFor(YearMonth(2026, 12)), [d(2026, 12, 7)]);
    });
  });

  group('every week or two', () {
    test('every two weeks from a Friday', () {
      final rule = EveryWeeks(2, from: d(2026, 12, 4));
      final onPayday = rule.paydayAt(today, const []);
      expect(onPayday.last, today);
      expect(onPayday.next, d(2027, 1, 1));
      final before = rule.paydayAt(today.addDays(-1), const []);
      expect(before.last, d(2026, 12, 4));
      expect(before.next, today);
    });

    test('a start date after today still counts back', () {
      final rule = EveryWeeks(1, from: d(2027, 1, 8));
      final p = rule.paydayAt(today, const []);
      expect(p.last, today);
      expect(p.next, d(2026, 12, 25));
    });
  });

  group('any day between two dates', () {
    const rule = PayWindow(29, 5);
    final salary = inflow(id: 1, at: eat(2026, 11, 30), amount: kes(110000));
    final small = inflow(id: 2, at: eat(2026, 11, 29), amount: kes(500));

    test('the cycle starts when the salary lands, and runs to the 5th', () {
      final p = rule.paydayAt(today, [salary, small]);
      expect(p.last, d(2026, 11, 30));
      expect(p.next, d(2027, 1, 5));
      final cycle = payCycleOf(p, today: today)!;
      expect(cycle.first, d(2026, 11, 30));
      expect(cycle.last, d(2027, 1, 4));
      expect(p.nextAfter(today), d(2027, 1, 5));
    });

    test('until it comes, plans run to the later date', () {
      final p = rule.paydayAt(d(2026, 12, 30), [salary, small]);
      expect(p.last, d(2026, 11, 30));
      expect(p.next, d(2027, 1, 5));
    });

    test('a small receipt in the window does not start a cycle', () {
      final receipt = inflow(id: 3, at: eat(2026, 12, 29), amount: kes(500));
      final p = rule.paydayAt(d(2026, 12, 30), [salary, receipt]);
      expect(p.last, d(2026, 11, 30));
    });

    test('a new cycle starts the day the next salary lands', () {
      final next = inflow(id: 4, at: eat(2027, 1, 2), amount: kes(112000));
      final p = rule.paydayAt(d(2027, 1, 3), [salary, next]);
      expect(p.last, d(2027, 1, 2));
      expect(p.next, d(2027, 2, 5));
    });

    test('with no money in the window, the cycle starts on the later date', () {
      final p = rule.paydayAt(d(2027, 1, 6), [salary]);
      expect(p.last, d(2027, 1, 5));
      expect(p.next, d(2027, 2, 5));
      expect(rule.paydayAt(today, const []).last, d(2026, 12, 5));
    });

    test('a window inside one month', () {
      const inMonth = PayWindow(25, 28);
      expect(inMonth.windowOpening(YearMonth(2027, 2)), (
        start: d(2027, 2, 25),
        end: d(2027, 2, 28),
      ));
      expect(inMonth.upcoming(today), [
        d(2026, 12, 28),
        d(2027, 1, 28),
        d(2027, 2, 28),
      ]);
    });
  });

  test('rules read back from settings; anything else is from messages', () {
    final rules = <PaydayRule>[
      const MonthlyDate(28),
      const MonthlyDate(0, weekend: WeekendMove.stay),
      const MonthlyWeekday(-1, DateTime.friday),
      const PayWindow(29, 5),
      EveryWeeks(2, from: d(2026, 12, 4)),
    ];
    for (final r in rules) {
      final back = PaydayRule.fromJson(r.toJson())!;
      expect(back.toJson(), r.toJson());
      expect(back.label, r.label);
    }
    expect(PaydayRule.fromJson(null), isNull);
    expect(PaydayRule.fromJson({'kind': 'date', 'day': 40}), isNull);
    expect(PaydayRule.fromJson({'kind': 'weeks', 'every': 3}), isNull);
    expect(PaydayRule.fromJson({'kind': 'window', 'from': 5, 'to': 5}), isNull);
  });

  test('labels', () {
    expect(const MonthlyDate(28).label, 'The 28th · weekends: Friday before');
    expect(
      const MonthlyWeekday(-1, DateTime.friday).label,
      'Last Friday of each month',
    );
    expect(const PayWindow(29, 5).label, 'Between the 29th and the 5th');
    expect(
      EveryWeeks(2, from: d(2026, 12, 4)).label,
      'Every two weeks · Fridays',
    );
  });

  test('without a rule, the payday is learnt from messages', () {
    expect(paydayFor(null, const [], today: today), isNull);
  });

  group('pay cycles back from today', () {
    test('by a rule: each cycle runs to the day before the next', () {
      const rule = MonthlyDate(29, weekend: WeekendMove.stay);
      final current = payCycleOf(rule.paydayAt(today, const []), today: today)!;
      expect(current, (first: d(2026, 11, 29), last: d(2026, 12, 28)));
      final cycles = payCyclesTo(current, rule, const [], since: d(2026, 9, 1));
      expect(cycles, [
        (first: d(2026, 11, 29), last: d(2026, 12, 28)),
        (first: d(2026, 10, 29), last: d(2026, 11, 28)),
        (first: d(2026, 9, 29), last: d(2026, 10, 28)),
      ]);
    });

    test('learnt from messages: each cycle starts where the money came', () {
      final salary = [
        for (final (i, (m, day)) in [
          (6, 25),
          (7, 24),
          (8, 25),
          (9, 25),
          (10, 23),
          (11, 25),
          (12, 15),
        ].indexed)
          inflow(
            id: 900 + i,
            at: eat(2026, m, day, 7),
            amount: kes(90000),
            payeeId: 7,
          ),
      ];
      final current = payCycleOf(
        paydayFor(null, salary, today: today),
        today: today,
      )!;
      expect(current.first, d(2026, 12, 15));
      final cycles = payCyclesTo(
        current,
        null,
        salary,
        since: d(2026, 10, 1),
        count: 3,
      );
      expect(cycles, [
        current,
        (first: d(2026, 11, 25), last: d(2026, 12, 14)),
        (first: d(2026, 10, 23), last: d(2026, 11, 24)),
      ]);
    });

    test('stops where no payday is found', () {
      final current = (first: d(2026, 12, 1), last: d(2026, 12, 18));
      expect(payCyclesTo(current, null, const [], since: d(2026, 1, 1)), [
        current,
      ]);
    });
  });
}
