import '../income/payday_rule.dart';
import '../ledger/ledger_entry.dart';
import '../ledger/ledger_role.dart';
import '../time/calendar.dart';
import 'spending_charts.dart';

/// The stretches of time Insights can show.
enum InsightsTimeKind {
  thisWeek,
  thisMonth,
  lastMonth,
  last3Months,
  thisYear,

  /// One calendar month, stepped to with the arrows.
  month,

  /// A start and an end date picked.
  custom,

  /// One pay cycle: a payday to the day before the next, stepped to with
  /// the arrows.
  payCycle,
}

/// Money out (spending) or money in (income).
enum MoneyFlow { moneyOut, moneyIn }

/// The time Insights shows.
class InsightsTime {
  const InsightsTime._(
    this.kind, {
    this.month,
    this.start,
    this.end,
    this.before,
  });

  const InsightsTime.preset(InsightsTimeKind kind) : this._(kind);

  /// [month], whole.
  const InsightsTime.month(YearMonth month)
    : this._(InsightsTimeKind.month, month: month);

  /// [start] to [end], both days included.
  const InsightsTime.custom(CalendarDate start, CalendarDate end)
    : this._(InsightsTimeKind.custom, start: start, end: end);

  /// The pay cycle [start] to [end], both days included, compared with
  /// the cycle from [before] (when known) to the day before [start].
  const InsightsTime.payCycle(
    CalendarDate start,
    CalendarDate end, {
    CalendarDate? before,
  }) : this._(
         InsightsTimeKind.payCycle,
         start: start,
         end: end,
         before: before,
       );

  /// The pay cycle at [index] in [cycles] (newest first), compared with
  /// the one before it; null past either end.
  static InsightsTime? payCycleIn(List<PayCycle> cycles, int index) {
    if (index < 0 || index >= cycles.length) return null;
    final c = cycles[index];
    return InsightsTime.payCycle(
      c.first,
      c.last,
      before: index + 1 < cycles.length ? cycles[index + 1].first : null,
    );
  }

  final InsightsTimeKind kind;
  final YearMonth? month;
  final CalendarDate? start;
  final CalendarDate? end;

  /// The first day of the pay cycle before, for a pay cycle.
  final CalendarDate? before;

  /// Where this pay cycle is in [cycles] (newest first); null for any
  /// other time, or a cycle not among them.
  int? cycleIndexIn(List<PayCycle> cycles) {
    if (kind != InsightsTimeKind.payCycle) return null;
    final i = cycles.indexWhere((c) => c.first == start && c.last == end);
    return i < 0 ? null : i;
  }

  /// The days shown, `[start, end)`, around [today].
  ChartWindow window(CalendarDate today, {int? weekStartsOn}) {
    final m = today.yearMonth;
    return switch (kind) {
      InsightsTimeKind.thisWeek => ChartWindow.of(
        ChartPeriod.week,
        today,
        weekStartsOn: weekStartsOn,
      ),
      InsightsTimeKind.thisMonth => ChartWindow(m.firstDay, m.next.firstDay),
      InsightsTimeKind.lastMonth => ChartWindow(
        m.previous.firstDay,
        m.firstDay,
      ),
      InsightsTimeKind.last3Months => ChartWindow(
        m.addMonths(-3).firstDay,
        m.firstDay,
      ),
      InsightsTimeKind.thisYear => ChartWindow.of(ChartPeriod.year, today),
      InsightsTimeKind.month => ChartWindow(
        month!.firstDay,
        month!.next.firstDay,
      ),
      InsightsTimeKind.custom ||
      InsightsTimeKind.payCycle => ChartWindow(start!, end!.addDays(1)),
    };
  }

  /// The stretch just before [window], to compare with: the month before a
  /// month, the year before a year, the cycle before a pay cycle, otherwise
  /// as many days just before.
  ChartWindow previous(ChartWindow window) {
    final s = window.start;
    if (kind == InsightsTimeKind.payCycle && before != null) {
      return ChartWindow(before!, s);
    }
    final wholeMonths = s.day == 1 && window.end.day == 1 && window.days >= 28;
    if (wholeMonths) {
      final months =
          (window.end.year - s.year) * 12 + window.end.month - s.month;
      return ChartWindow(s.yearMonth.addMonths(-months).firstDay, s);
    }
    return ChartWindow(s.addDays(-window.days), s);
  }

  /// One calendar month: the arrows step it.
  YearMonth? shownMonth(CalendarDate today) {
    // A pay cycle steps by cycles, even one that is a calendar month.
    if (kind == InsightsTimeKind.payCycle) return null;
    final w = window(today);
    final s = w.start;
    return s.day == 1 && w.end == s.yearMonth.next.firstDay
        ? s.yearMonth
        : null;
  }

  @override
  bool operator ==(Object other) =>
      other is InsightsTime &&
      other.kind == kind &&
      other.month == month &&
      other.start == start &&
      other.end == end &&
      other.before == before;

  @override
  int get hashCode => Object.hash(kind, month, start, end, before);
}

/// What Insights shows: a time, some or all accounts, and money out or in.
/// Charts, breakdowns, totals, findings and the Report all follow it.
class InsightsFilter {
  const InsightsFilter({
    this.time = const InsightsTime.preset(InsightsTimeKind.thisMonth),
    this.accountIds,
    this.flow = MoneyFlow.moneyOut,
  });

  final InsightsTime time;

  /// The accounts picked; null for all.
  final Set<int>? accountIds;
  final MoneyFlow flow;

  bool get moneyIn => flow == MoneyFlow.moneyIn;

  InsightsFilter copyWith({
    InsightsTime? time,
    Set<int>? Function()? accountIds,
    MoneyFlow? flow,
  }) => InsightsFilter(
    time: time ?? this.time,
    accountIds: accountIds == null ? this.accountIds : accountIds(),
    flow: flow ?? this.flow,
  );

  /// [entries] as the accounts picked see them: entries on other accounts
  /// are left out; a move between two picked accounts stays a move, left
  /// out of totals as on Home; a move to or from an account not picked
  /// counts as money out or in.
  List<LedgerEntry> onPicked(List<LedgerEntry> entries) {
    final picked = accountIds;
    if (picked == null) return entries;
    final accountOf = {for (final e in entries) e.id: e.accountId};
    return [
      for (final e in entries)
        if (picked.contains(e.accountId))
          if (_otherAccount(e, accountOf) case final other?
              when !picked.contains(other))
            e.asMoneyOutOrIn()
          else
            e,
    ];
  }

  static int? _otherAccount(LedgerEntry e, Map<int, int> accountOf) {
    if (roleOf(e) != LedgerRole.ownTransfer) return null;
    return e.transferAccountId ?? accountOf[e.transferPairId];
  }

  @override
  bool operator ==(Object other) =>
      other is InsightsFilter &&
      other.time == time &&
      other.flow == flow &&
      _sameSet(other.accountIds, accountIds);

  @override
  int get hashCode => Object.hash(
    time,
    flow,
    accountIds == null ? null : Object.hashAllUnordered(accountIds!),
  );
}

bool _sameSet(Set<int>? a, Set<int>? b) =>
    a == null || b == null ? a == b : a.length == b.length && a.containsAll(b);
