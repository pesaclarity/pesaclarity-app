import '../../core/money/money.dart';
import '../forecast/cash_flow_forecast.dart' show ordinalDay;
import '../ledger/ledger_entry.dart';
import '../ledger/ledger_role.dart';
import '../time/calendar.dart';
import '../time/week_start.dart';
import 'payday.dart';

/// Where a monthly payday moves when it falls on a weekend.
enum WeekendMove {
  before('Friday before'),
  after('Monday after'),
  stay('That day');

  const WeekendMove(this.label);

  final String label;
}

/// How the person is paid, set in Settings › Payday (mockup 27). Without a
/// rule the payday is learnt from messages ([Payday.of]). A rule only moves
/// where each pay cycle starts and ends: nothing recorded changes.
sealed class PaydayRule {
  const PaydayRule();

  /// The saved rule, or null for "From my messages" and for anything that
  /// does not read as a rule.
  static PaydayRule? fromJson(Map<String, Object?>? json) {
    if (json == null) return null;
    int? number(String key) => switch (json[key]) {
      final int n => n,
      _ => null,
    };
    switch (json['kind']) {
      case 'date':
        final day = number('day');
        final move = WeekendMove.values
            .where((m) => m.name == json['weekend'])
            .firstOrNull;
        if (day == null || day < 0 || day > 31 || move == null) return null;
        return MonthlyDate(day, weekend: move);
      case 'weekday':
        final nth = number('nth');
        final weekday = number('weekday');
        if (nth == null || weekday == null) return null;
        if (!(nth == -1 || (nth >= 1 && nth <= 4))) return null;
        if (weekday < DateTime.monday || weekday > DateTime.sunday) {
          return null;
        }
        return MonthlyWeekday(nth, weekday);
      case 'window':
        final from = number('from');
        final to = number('to');
        if (from == null || to == null) return null;
        if (from < 1 || from > 31 || to < 1 || to > 31 || from == to) {
          return null;
        }
        return PayWindow(from, to);
      case 'weeks':
        final every = number('every');
        final start = switch (json['from']) {
          final String s => DateTime.tryParse(s),
          _ => null,
        };
        if ((every != 1 && every != 2) || start == null) return null;
        return EveryWeeks(
          every!,
          from: CalendarDate(start.year, start.month, start.day),
        );
    }
    return null;
  }

  Map<String, Object?> toJson();

  /// A short line for the Settings row.
  String get label;

  /// The payday in force at [today] and the next one, from [history] where
  /// the rule needs arrivals (a [PayWindow]).
  Payday paydayAt(CalendarDate today, Iterable<LedgerEntry> history);

  /// The next [count] paydays after [today], as planned (a window's later
  /// date).
  List<CalendarDate> upcoming(CalendarDate today, {int count = 3});
}

/// A rule with set dates: [MonthlyDate], [MonthlyWeekday], [EveryWeeks].
sealed class _SetDates extends PaydayRule {
  const _SetDates();

  /// The paydays in [month], in order (a weekend move can take one out of
  /// its month).
  List<CalendarDate> datesFor(YearMonth month);

  CalendarDate _lastOnOrBefore(CalendarDate today) {
    for (var m = today.yearMonth.next; ; m = m.previous) {
      final dates = datesFor(m).reversed;
      for (final d in dates) {
        if (!d.isAfter(today)) return d;
      }
    }
  }

  CalendarDate _nextAfter(CalendarDate today) {
    for (var m = today.yearMonth.previous; ; m = m.next) {
      for (final d in datesFor(m)) {
        if (d.isAfter(today)) return d;
      }
    }
  }

  @override
  Payday paydayAt(CalendarDate today, Iterable<LedgerEntry> history) {
    final last = _lastOnOrBefore(today);
    final next = _nextAfter(today);
    return Payday(last: last, gapDays: last.daysUntil(next), next: next);
  }

  @override
  List<CalendarDate> upcoming(CalendarDate today, {int count = 3}) {
    final out = <CalendarDate>[];
    var from = today;
    while (out.length < count) {
      from = _nextAfter(from);
      out.add(from);
    }
    return out;
  }
}

/// A date each month: the 1st to the 31st, or the last day ([day] 0). A
/// date past the month's end is its last day.
final class MonthlyDate extends _SetDates {
  const MonthlyDate(this.day, {this.weekend = WeekendMove.before});

  /// 1 to 31, or 0 for the last day.
  final int day;
  final WeekendMove weekend;

  @override
  List<CalendarDate> datesFor(YearMonth month) {
    final d = day == 0 || day > month.dayCount ? month.dayCount : day;
    final date = CalendarDate(month.year, month.month, d);
    final shift = switch ((weekend, date.weekday)) {
      (WeekendMove.before, DateTime.saturday) => -1,
      (WeekendMove.before, DateTime.sunday) => -2,
      (WeekendMove.after, DateTime.saturday) => 2,
      (WeekendMove.after, DateTime.sunday) => 1,
      _ => 0,
    };
    return [date.addDays(shift)];
  }

  @override
  Map<String, Object?> toJson() => {
    'kind': 'date',
    'day': day,
    'weekend': weekend.name,
  };

  @override
  String get label {
    final date = day == 0 ? 'Last day' : 'The ${ordinalDay(day)}';
    return weekend == WeekendMove.stay
        ? '$date of each month'
        : '$date · weekends: ${weekend.label}';
  }
}

/// A weekday each month: the first to fourth, or the last ([nth] -1).
final class MonthlyWeekday extends _SetDates {
  const MonthlyWeekday(this.nth, this.weekday);

  final int nth;
  final int weekday;

  @override
  List<CalendarDate> datesFor(YearMonth month) {
    if (nth == -1) {
      final last = month.lastDay;
      return [last.addDays(-((last.weekday - weekday + 7) % 7))];
    }
    final first = month.firstDay;
    final firstMatch = first.addDays((weekday - first.weekday + 7) % 7);
    return [firstMatch.addDays(7 * (nth - 1))];
  }

  @override
  Map<String, Object?> toJson() => {
    'kind': 'weekday',
    'nth': nth,
    'weekday': weekday,
  };

  @override
  String get label =>
      '${nthLabel(nth)} ${weekdayFullName(weekday)} of each month';
}

/// First, Second, Third, Fourth or Last.
String nthLabel(int nth) => switch (nth) {
  1 => 'First',
  2 => 'Second',
  3 => 'Third',
  4 => 'Fourth',
  _ => 'Last',
};

/// Every week or every two weeks, counted from a payday on [from].
final class EveryWeeks extends _SetDates {
  const EveryWeeks(this.every, {required this.from});

  /// 1 or 2.
  final int every;
  final CalendarDate from;

  int get _step => 7 * every;

  @override
  List<CalendarDate> datesFor(YearMonth month) {
    final first = month.firstDay;
    final offset = from.daysUntil(first) % _step;
    var d = offset == 0 ? first : first.addDays(_step - offset);
    final out = <CalendarDate>[];
    while (month.contains(d)) {
      out.add(d);
      d = d.addDays(_step);
    }
    return out;
  }

  @override
  Map<String, Object?> toJson() => {
    'kind': 'weeks',
    'every': every,
    'from':
        '${from.year.toString().padLeft(4, '0')}-'
        '${from.month.toString().padLeft(2, '0')}-'
        '${from.day.toString().padLeft(2, '0')}',
  };

  @override
  String get label {
    final day = '${weekdayFullName(from.weekday)}s';
    return every == 1 ? 'Every week · $day' : 'Every two weeks · $day';
  }
}

/// Any day between two dates of the month, such as the 29th to the 5th of
/// the next. Plans run to the later date ([to]); a pay cycle starts on the
/// day the payer's money lands in the window, or on [to] if none does.
final class PayWindow extends PaydayRule {
  const PayWindow(this.from, this.to);

  final int from;
  final int to;

  /// The window that opens in [month]: [from] in it to [to] in it, or in
  /// the next month when [to] comes before [from]. Days past a month's
  /// end are its last day.
  ({CalendarDate start, CalendarDate end}) windowOpening(YearMonth month) {
    CalendarDate on(YearMonth m, int day) =>
        CalendarDate(m.year, m.month, day > m.dayCount ? m.dayCount : day);
    final start = on(month, from);
    final end = on(to < from ? month.next : month, to);
    return (start: start, end: end);
  }

  @override
  Payday paydayAt(CalendarDate today, Iterable<LedgerEntry> history) {
    final arrivals = [
      for (final e in history)
        if (e.currency == BaseCurrency.code &&
            e.amountMinor > 0 &&
            isMoneyArrived(e) &&
            !e.date.isAfter(today))
          e,
    ];
    // Windows that have opened, oldest first, from three months back.
    final windows = [
      for (
        var m = today.yearMonth.addMonths(-3);
        !windowOpening(m).start.isAfter(today);
        m = m.next
      )
        windowOpening(m),
    ];
    CalendarDate? last;
    var lastAmount = 0;
    for (final w in windows) {
      // The payer's money: the largest arrival in the window, and at least
      // half of the last window's, so a small receipt does not start a
      // pay cycle.
      LedgerEntry? landed;
      for (final e in arrivals) {
        if (e.date.isBefore(w.start) || e.date.isAfter(w.end)) continue;
        if (e.amountMinor * 2 < lastAmount) continue;
        if (landed == null ||
            e.amountMinor > landed.amountMinor ||
            (e.amountMinor == landed.amountMinor &&
                e.date.isBefore(landed.date))) {
          landed = e;
        }
      }
      if (landed != null) {
        last = landed.date;
        lastAmount = landed.amountMinor;
      } else if (!w.end.isAfter(today)) {
        last = w.end;
      }
    }
    // The next payday is the later date of the first window not yet paid.
    final paidThisWindow = last != null && !last.isBefore(windows.last.start);
    final next = paidThisWindow
        ? windowOpening(windows.last.start.yearMonth.next).end
        : windows.last.end;
    final from =
        last ?? windowOpening(windows.last.start.yearMonth.previous).end;
    return Payday(last: from, gapDays: from.daysUntil(next), next: next);
  }

  @override
  List<CalendarDate> upcoming(CalendarDate today, {int count = 3}) {
    final out = <CalendarDate>[];
    for (var m = today.yearMonth.previous; out.length < count; m = m.next) {
      final end = windowOpening(m).end;
      if (end.isAfter(today)) out.add(end);
    }
    return out;
  }

  @override
  Map<String, Object?> toJson() => {'kind': 'window', 'from': from, 'to': to};

  @override
  String get label =>
      'Between the ${ordinalDay(from)} and the ${ordinalDay(to)}';
}

/// The payday in force at [today]: by [rule] when one is set, otherwise
/// learnt from messages in [history].
Payday? paydayFor(
  PaydayRule? rule,
  Iterable<LedgerEntry> history, {
  required CalendarDate today,
}) => rule == null
    ? Payday.of(history, today: today)
    : rule.paydayAt(today, history);

/// One pay cycle: a payday ([first]) to the day before the next ([last]),
/// both included.
typedef PayCycle = ({CalendarDate first, CalendarDate last});

/// [current] and the pay cycles before it, newest first. Each earlier
/// cycle starts on the payday in force the day before the next cycle starts
/// ([paydayFor], as today's payday is found) and ends the day before that
/// next cycle. Stops where no earlier payday is found, before [since], or
/// at [count] cycles.
List<PayCycle> payCyclesTo(
  PayCycle current,
  PaydayRule? rule,
  Iterable<LedgerEntry> history, {
  required CalendarDate since,
  int count = 26,
}) {
  final out = <PayCycle>[current];
  while (out.length < count) {
    final next = out.last.first;
    final payday = paydayFor(rule, history, today: next.addDays(-1));
    if (payday == null || !payday.last.isBefore(next)) break;
    if (payday.last.isBefore(since)) break;
    out.add((first: payday.last, last: next.addDays(-1)));
  }
  return out;
}
