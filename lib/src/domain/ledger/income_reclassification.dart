import '../../core/money/money.dart';
import '../time/calendar.dart';
import 'ledger_entry.dart';
import 'ledger_role.dart';

/// One month's income before and after version 66's rule (audit N03).
class MonthIncomeChange {
  const MonthIncomeChange({
    required this.month,
    required this.beforeMinor,
    required this.afterMinor,
    required this.waitingCount,
  });

  final YearMonth month;

  /// Income as counted before version 66: today's income plus the money in
  /// nobody filed that used to count ([isUnfiledIncome]).
  final int beforeMinor;

  /// Income as counted now.
  final int afterMinor;

  /// How many unfiled inflows moved out of income that month.
  final int waitingCount;

  /// What the month's income lost: never negative.
  int get changeMinor => beforeMinor - afterMinor;
}

/// Why historical income figures changed after version 66, computed on the
/// phone from the entries themselves (audit N03), and the money in that now
/// waits for the person to say what it was.
///
/// Nothing is rewritten: an inflow that moved out of income is listed in
/// [reviewQueue] until the person files it (as salary, a gift, a loan...),
/// and filing it is their explicit choice.
class IncomeReclassification {
  factory IncomeReclassification.of(
    Iterable<LedgerEntry> entries, {
    String? currency,
  }) {
    currency ??= BaseCurrency.code;
    final after = <YearMonth, int>{};
    final moved = <YearMonth, int>{};
    final counts = <YearMonth, int>{};
    final queue = <LedgerEntry>[];
    for (final e in entries) {
      if (e.currency != currency) continue;
      final month = e.date.yearMonth;
      final income = incomeOf(e);
      if (income != 0) after[month] = (after[month] ?? 0) + income;
      if (isUnfiledIncome(e)) {
        moved[month] = (moved[month] ?? 0) + e.amountMinor;
        counts[month] = (counts[month] ?? 0) + 1;
        queue.add(e);
      }
    }
    final months = {...after.keys, ...moved.keys}.toList()
      ..sort((a, b) => a.compareTo(b));
    queue.sort((a, b) => b.date.compareTo(a.date));
    return IncomeReclassification._(
      months: List.unmodifiable([
        for (final m in months)
          MonthIncomeChange(
            month: m,
            afterMinor: after[m] ?? 0,
            beforeMinor: (after[m] ?? 0) + (moved[m] ?? 0),
            waitingCount: counts[m] ?? 0,
          ),
      ]),
      reviewQueue: List.unmodifiable(queue),
    );
  }

  const IncomeReclassification._({
    required this.months,
    required this.reviewQueue,
  });

  /// Every month with income before or after, oldest first.
  final List<MonthIncomeChange> months;

  /// Unfiled money in that no longer counts as income, newest first.
  final List<LedgerEntry> reviewQueue;

  /// Only the months whose income changed.
  Iterable<MonthIncomeChange> get changed =>
      months.where((m) => m.changeMinor != 0);

  int get totalChangeMinor => months.fold(0, (s, m) => s + m.changeMinor);
}
