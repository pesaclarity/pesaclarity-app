import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/savings/rate_history.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

// Worked by hand: a day's interest is balance × rate ÷ 10,000 ÷ 365.
// KES 36,500.00 (3,650,000 cents) at 10% (1,000) earns KES 10.00 a day.

void main() {
  final dec1 = CalendarDate(2026, 12, 1);

  EarningsEstimate estimate(
    RateSchedule rates, {
    required CalendarDate from,
    required CalendarDate until,
    required int Function(CalendarDate) balanceOn,
  }) => EarningsEstimate.over(
    rates: rates,
    from: from,
    until: until,
    balanceOn: balanceOn,
  );

  group('RateSchedule', () {
    test('the rate in force on a day is the latest that began by then', () {
      final rates = RateSchedule([
        RatePeriod(from: CalendarDate(2026, 6, 1), basisPoints: 735),
        RatePeriod(from: dec1, basisPoints: 630),
      ]);
      expect(rates.on(CalendarDate(2026, 5, 31)), isNull);
      expect(rates.on(CalendarDate(2026, 6, 1))!.basisPoints, 735);
      expect(rates.on(CalendarDate(2026, 11, 30))!.basisPoints, 735);
      expect(rates.on(dec1)!.basisPoints, 630);
      expect(rates.lastDayOf(0), CalendarDate(2026, 11, 30));
      expect(rates.lastDayOf(1), isNull);
    });

    test('two rates for the same day: the later one stands', () {
      final rates = RateSchedule([
        RatePeriod(from: dec1, basisPoints: 630),
        RatePeriod(from: dec1, basisPoints: 650),
      ]);
      expect(rates.periods.map((p) => p.basisPoints), [650]);
    });
  });

  group('EarningsEstimate.over', () {
    test('simple: KES 36,500 at 10% for 10 days is KES 100.00', () {
      final e = estimate(
        RateSchedule([RatePeriod(from: dec1, basisPoints: 1000)]),
        from: dec1,
        until: dec1.addDays(10),
        balanceOn: (_) => 3650000,
      );
      expect((e.grossMinor, e.days, e.from), (10000, 10, dec1));
    });

    test('each day at the rate in force that day, not today\'s rate', () {
      // 5 days at 10% (KES 10.00 a day) and 5 at 7.3% (KES 7.30 a day):
      // KES 50.00 + KES 36.50 = KES 86.50. At today's rate for all ten it
      // would be KES 73.00.
      final e = estimate(
        RateSchedule([
          RatePeriod(from: dec1, basisPoints: 1000),
          RatePeriod(from: dec1.addDays(5), basisPoints: 730),
        ]),
        from: dec1,
        until: dec1.addDays(10),
        balanceOn: (_) => 3650000,
      );
      expect(e.grossMinor, 8650);
    });

    test('days before the first rate, or with nothing held, earn nothing', () {
      // Rate from 4 Dec; nothing held on 5 Dec; held on 4 and 6 Dec:
      // KES 20.00.
      final e = estimate(
        RateSchedule([RatePeriod(from: dec1.addDays(3), basisPoints: 1000)]),
        from: dec1,
        until: dec1.addDays(6),
        balanceOn: (d) => d == dec1.addDays(4) ? -500 : 3650000,
      );
      expect((e.grossMinor, e.days), (2000, 6));
    });

    test('the balance each day is the one held at its end', () {
      // KES 36,500 for 2 days, then KES 73,000 for 2 days:
      // 2 × KES 10.00 + 2 × KES 20.00 = KES 60.00.
      final e = estimate(
        RateSchedule([RatePeriod(from: dec1, basisPoints: 1000)]),
        from: dec1,
        until: dec1.addDays(4),
        balanceOn: (d) => d.isBefore(dec1.addDays(2)) ? 3650000 : 7300000,
      );
      expect(e.grossMinor, 6000);
    });

    test('simple sums before rounding: a cent a day does not drift', () {
      // KES 100 at 10% earns 2.74 cents a day: 3 days are 8.22 cents,
      // shown as 8; rounding each day would give 9.
      final e = estimate(
        RateSchedule([RatePeriod(from: dec1, basisPoints: 1000)]),
        from: dec1,
        until: dec1.addDays(3),
        balanceOn: (_) => 10000,
      );
      expect(e.grossMinor, 8);
    });

    test('compound daily adds each day\'s interest to what earns', () {
      // KES 3.65m at 10%: day 1 KES 1,000.00; day 2 on KES 3,651,000.00
      // is KES 1,000.27. Simple would be KES 2,000.00.
      final e = estimate(
        RateSchedule([
          RatePeriod(
            from: dec1,
            basisPoints: 1000,
            kind: InterestKind.compound,
            compounding: Compounding.daily,
          ),
        ]),
        from: dec1,
        until: dec1.addDays(2),
        balanceOn: (_) => 365000000,
      );
      expect(e.grossMinor, 200027);
    });

    test('compound monthly adds interest at the end of the month', () {
      // 29 and 30 Nov: KES 1,000.00 each, added on 30 Nov; 1 Dec on
      // KES 3,652,000.00 is KES 1,000.55. Daily would give KES 3,000.82.
      final e = estimate(
        RateSchedule([
          RatePeriod(
            from: CalendarDate(2026, 11, 1),
            basisPoints: 1000,
            kind: InterestKind.compound,
            compounding: Compounding.monthly,
          ),
        ]),
        from: CalendarDate(2026, 11, 29),
        until: CalendarDate(2026, 12, 2),
        balanceOn: (_) => 365000000,
      );
      expect(e.grossMinor, 300055);
    });

    test('HX-42: once real interest lands, the estimate stops compounding '
        'on its own interest', () {
      // KES 3.65m at 10%, compound daily. Day 1 earns KES 1,000.00. The
      // bank credits KES 1,000.00 on day 2, so the balance holds it from
      // then: day 2 earns on KES 3,651,000.00 (KES 1,000.27), not on that
      // and the estimate of it too (KES 1,000.55).
      final e = EarningsEstimate.over(
        rates: RateSchedule([
          RatePeriod(
            from: dec1,
            basisPoints: 1000,
            kind: InterestKind.compound,
            compounding: Compounding.daily,
          ),
        ]),
        from: dec1,
        until: dec1.addDays(2),
        balanceOn: (day) => day == dec1 ? 365000000 : 365100000,
        interestLanded: {dec1.addDays(1)},
      );
      expect(e.grossMinor, 100000 + 100027);
    });

    test('a rate with no kind is estimated as simple', () {
      final e = estimate(
        RateSchedule([RatePeriod(from: dec1, basisPoints: 1000)]),
        from: dec1,
        until: dec1.addDays(2),
        balanceOn: (_) => 365000000,
      );
      expect(e.grossMinor, 200000);
    });
  });
}
