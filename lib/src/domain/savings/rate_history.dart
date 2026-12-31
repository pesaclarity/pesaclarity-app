import '../time/calendar.dart';
import 'interest_estimate.dart' show daysInYear;

/// How a rate's interest is counted, when a source says (D-25). Null on a
/// [RatePeriod] means nobody has said: it is estimated as simple.
enum InterestKind { simple, compound }

/// How often compound interest is added to what earns.
enum Compounding { daily, monthly, quarterly, yearly }

/// One rate in an account's history (version 113, R-10): the yearly rate
/// in force from [from] until the next one.
class RatePeriod {
  const RatePeriod({
    required this.from,
    required this.basisPoints,
    this.kind,
    this.compounding,
    this.source = 'user',
  });

  /// The first day the rate applies.
  final CalendarDate from;

  /// Yearly rate in basis points (630 = 6.3%), before tax.
  final int basisPoints;
  final InterestKind? kind;
  final Compounding? compounding;

  /// Who said it: `user`, `existing` (kept before version 113), `message`
  /// or `statement`.
  final String source;
}

/// An account's rates by the day they applied from, oldest first. Two set
/// for the same day: the later one stands for that day.
class RateSchedule {
  RateSchedule(Iterable<RatePeriod> periods)
    : periods = List.unmodifiable(_byDay(periods));

  final List<RatePeriod> periods;

  static List<RatePeriod> _byDay(Iterable<RatePeriod> periods) {
    final byDay = <CalendarDate, RatePeriod>{};
    for (final p in periods) {
      byDay[p.from] = p;
    }
    return byDay.values.toList()..sort((a, b) => a.from.compareTo(b.from));
  }

  bool get isEmpty => periods.isEmpty;

  /// The rate in force on [day]; null before the first.
  RatePeriod? on(CalendarDate day) {
    RatePeriod? found;
    for (final p in periods) {
      if (p.from.isAfter(day)) break;
      found = p;
    }
    return found;
  }

  /// The last day [periods]`[i]` applied, the day before the next began;
  /// null for the rate in force now.
  CalendarDate? lastDayOf(int i) =>
      i + 1 < periods.length ? periods[i + 1].from.addDays(-1) : null;
}

/// What an account is estimated to have earned (D-25): never income, and
/// never added to a confirmed balance or earning.
class EarningsEstimate {
  const EarningsEstimate({
    required this.grossMinor,
    required this.from,
    required this.days,
  });

  /// Interest before tax, rounded half up to the minor unit.
  final int grossMinor;

  /// The first day counted.
  final CalendarDate from;

  /// How many whole days were counted.
  final int days;

  /// Interest for each whole day from [from] up to [until] (not counted:
  /// it is not over), on the balance [balanceOn] gives at the end of the
  /// day, at the rate in force that day (actual/365). A day before the
  /// first rate, or with nothing held, earns nothing.
  ///
  /// Simple unless the day's rate says compound: then what has built up
  /// is added to what earns at the end of each compounding period. One
  /// rounding per amount added, so a long period does not drift.
  ///
  /// [interestLanded] are the days real interest was credited, so that
  /// [balanceOn] already holds it from then on (HX-42). From such a day
  /// the estimate stops adding its own interest to what earns: it would
  /// otherwise earn twice, once as the real interest in the balance and
  /// once as the estimate of it. What it estimated stays in the estimate.
  static EarningsEstimate over({
    required RateSchedule rates,
    required CalendarDate from,
    required CalendarDate until,
    required int Function(CalendarDate day) balanceOn,
    Set<CalendarDate> interestLanded = const {},
  }) {
    const divisor = 10000 * daysInYear;
    // Estimated interest added to what earns.
    var credited = 0;
    // Estimated interest set aside once real interest landed: still in
    // the estimate, no longer earning.
    var setAside = 0;
    // Built up and not yet added, in minor units times [divisor].
    var pending = 0;
    var days = 0;
    for (var day = from; day.isBefore(until); day = day.addDays(1)) {
      days++;
      if (interestLanded.contains(day)) {
        setAside += credited;
        credited = 0;
      }
      final rate = rates.on(day);
      if (rate == null) continue;
      final earning = balanceOn(day) + credited;
      if (earning > 0) pending += earning * rate.basisPoints;
      if (rate.kind == InterestKind.compound &&
          _periodEnds(day, rate.compounding ?? Compounding.daily)) {
        credited += (pending + divisor ~/ 2) ~/ divisor;
        pending = 0;
      }
    }
    return EarningsEstimate(
      grossMinor: setAside + credited + (pending + divisor ~/ 2) ~/ divisor,
      from: from,
      days: days,
    );
  }

  static bool _periodEnds(CalendarDate day, Compounding every) {
    final lastOfMonth = day == day.yearMonth.lastDay;
    return switch (every) {
      Compounding.daily => true,
      Compounding.monthly => lastOfMonth,
      Compounding.quarterly => lastOfMonth && day.month % 3 == 0,
      Compounding.yearly => lastOfMonth && day.month == 12,
    };
  }
}
