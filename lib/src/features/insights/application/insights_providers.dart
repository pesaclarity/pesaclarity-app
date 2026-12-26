import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/categories_repository.dart';
import '../../../data/repositories/journal_repository.dart';
import '../../../data/repositories/leakage_repository.dart';
import '../../../data/repositories/plan_payments_repository.dart';
import '../../../data/repositories/priorities_repository.dart';
import '../../../data/repositories/tags_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/books/journal_balances.dart';
import '../../../domain/income/payday_rule.dart';
import '../../../domain/insights/category_breakdown.dart';
import '../../../domain/insights/findings.dart';
import '../../../domain/insights/first_insight.dart';
import '../../../domain/insights/insights_filter.dart';
import '../../../domain/insights/insights_summary.dart';
import '../../../domain/insights/month_look_back.dart';
import '../../../domain/insights/spending_charts.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/ledger/ledger_totals.dart';
import '../../../domain/priorities/spending_priorities.dart';
import '../../../domain/time/calendar.dart';
import '../../ledger/application/ledger_queries_providers.dart';
import '../../settings/application/week_start_provider.dart';
import '../../sms/application/scan_range_provider.dart';

/// What Insights shows: the time, the accounts and money out or in. The
/// charts, breakdowns, totals, findings and the Report all follow it.
class InsightsFilterController extends Notifier<InsightsFilter> {
  @override
  InsightsFilter build() => const InsightsFilter();

  void setTime(InsightsTime time) => state = state.copyWith(time: time);

  /// [ids], or every account when null or empty.
  void setAccounts(Set<int>? ids) => state = state.copyWith(
    accountIds: () => ids == null || ids.isEmpty ? null : {...ids},
  );

  void setFlow(MoneyFlow flow) => state = state.copyWith(flow: flow);

  /// The month [by] months from the one shown (or the one holding the end
  /// of the time shown).
  void stepMonth(int by, CalendarDate today) {
    final w = state.time.window(today);
    final month = state.time.shownMonth(today) ?? w.end.addDays(-1).yearMonth;
    state = state.copyWith(time: InsightsTime.month(month.addMonths(by)));
  }

  /// The pay cycle [by] cycles from the one shown in [cycles] (newest
  /// first); nothing changes past either end or off a pay cycle.
  void stepCycle(int by, List<PayCycle> cycles) {
    final at = state.time.cycleIndexIn(cycles);
    if (at == null) return;
    final time = InsightsTime.payCycleIn(cycles, at - by);
    if (time != null) state = state.copyWith(time: time);
  }
}

final insightsFilterProvider =
    NotifierProvider<InsightsFilterController, InsightsFilter>(
      InsightsFilterController.new,
    );

/// The days the filter shows and the days compared with, around today.
final insightsWindowProvider =
    Provider<({ChartWindow now, ChartWindow before})>((ref) {
      final filter = ref.watch(insightsFilterProvider);
      final today = CalendarDate.local(ref.watch(clockProvider)());
      final now = filter.time.window(
        today,
        weekStartsOn: ref.watch(weekStartsOnProvider),
      );
      return (now: now, before: filter.time.previous(now));
    });

/// The entries from [from] to [to] on the accounts the filter picked (see
/// [InsightsFilter.onPicked]), with the journal to read them by. Picking
/// accounts picks records, never other rules (L1-1): the journal stays,
/// with daily Fuliza charges on the accounts picked, and a move the pick
/// recasts as money out or in reads as its record says.
Future<(List<LedgerEntry>, JournalBalances?)> _filtered(
  Ref ref, {
  required DateTime from,
  required DateTime to,
  InsightsFilter? of,
}) async {
  final InsightsFilter filter = of ?? ref.watch(insightsFilterProvider);
  final entries = await _withOutside(
    ref,
    await ref
        .watch(transactionsRepositoryProvider)
        .categoryEntries(from: from, to: to),
    from: from,
    to: to,
  );
  final journal = await readJournal(ref);
  final picked = filter.accountIds;
  if (picked == null) return (entries, journal);
  final shown = filter.onPicked(entries);
  final kept = Set<LedgerEntry>.identity()..addAll(entries);
  return (
    shown,
    journal.onAccounts(
      picked,
      readAlone: {
        for (final e in shown)
          if (!kept.contains(e)) e.id,
      },
    ),
  );
}

/// [entries] with the bills marked paid from outside the app in
/// `[from, to)`: spending on no account, so picking accounts leaves them
/// out (L1-3).
Future<List<LedgerEntry>> _withOutside(
  Ref ref,
  List<LedgerEntry> entries, {
  required DateTime from,
  required DateTime to,
}) async => withOutsidePayments(
  entries,
  await ref
      .watch(planPaymentsRepositoryProvider)
      .outsidePayments(from: from, to: to),
);

/// The month the filter ends in (this month at the latest): its leakages, its change on the month
/// before, and the six-month spending trend, on the accounts picked.
/// Updates as the ledger changes, so a tab opened before the first messages
/// or statement were read fills once they are.
final insightsSummaryProvider = FutureProvider<InsightsSummary>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final last = ref.watch(insightsWindowProvider).now.end.addDays(-1);
  // A time that runs past today ends, for the trend, this month.
  final month = (last.isAfter(today) ? today : last).yearMonth;
  // Each month's totals from the query layer (doc 20 §7), on the accounts
  // the filter picked; read first, so what follows reads the same journal.
  final queries = await readLedgerQueries(ref);
  // A month before the trend's first month lets Fuliza repayments find their
  // draws.
  final (entries, journal) = await _filtered(
    ref,
    from: month.addMonths(-6).startInstant,
    to: month.endInstant,
  );
  final picked = ref.watch(insightsFilterProvider).accountScope;
  final spaceId = ref.watch(activeSpaceIdProvider);
  // What the rules find is recorded as potential by `raiseLeakage`, a job
  // (DB-17); potential leakage counts nothing, so reading writes nothing.
  return InsightsSummary.of(
    entries,
    month: month,
    journal: journal,
    // Confirmed leakage only counts (D-L).
    leakageAssessments: await ref.watch(leakageRepositoryProvider).all(),
    totalsOf: (m) => queries
        .totals(FinancialScope.month(spaceId, m, accounts: picked))
        .value,
  );
});

/// Money in, spending and fees in the days the filter shows, on the
/// accounts picked: the figures under Insights' period. Read from the same
/// entries and journal as [insightsSummaryProvider] reads a month, so one
/// calendar month gives its totals exactly.
final insightsWindowTotalsProvider = FutureProvider<LedgerTotals>((ref) async {
  ref.watch(ledgerChangesProvider);
  final window = ref.watch(insightsWindowProvider).now;
  final queries = await readLedgerQueries(ref);
  return queries
      .totals(
        FinancialScope(
          spaceId: ref.watch(activeSpaceIdProvider),
          from: window.start.startInstant,
          to: window.end.startInstant,
          asOf: window.end.startInstant,
          accounts: ref.watch(insightsFilterProvider).accountScope,
        ),
      )
      .value;
});

/// Tag names by id.
final tagNamesProvider = StreamProvider<Map<int, String>>(
  (ref) => ref
      .watch(tagsRepositoryProvider)
      .watchAll()
      .map((tags) => {for (final t in tags) t.id: t.name}),
);

/// Income, spending, leakages and Fuliza fees over the period the first scan
/// read, up to the end of today. Every message reads from the first
/// transaction found.
final firstInsightProvider = FutureProvider<FirstInsight>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final range = await ref.watch(scanRangeProvider.future);
  final to = today.addDays(1).startInstant;
  final start = range.firstDay(today)?.startInstant ?? DateTime.utc(2000);
  final entries = await _withOutside(
    ref,
    await ref
        .watch(transactionsRepositoryProvider)
        .categoryEntries(from: start, to: to),
    from: start,
    to: to,
  );
  final from =
      range.firstDay(today)?.startInstant ??
      (entries.isEmpty ? today.startInstant : entries.first.occurredAt);
  return FirstInsight.of(
    entries,
    from: from,
    to: to,
    journal: await readJournal(ref),
  );
});

/// Spending (or money in) by category in the time filtered, and day by
/// day against the time before. Updates as the ledger changes.
final spendingChartProvider = FutureProvider<SpendingChart>((ref) async {
  ref.watch(ledgerChangesProvider);
  final filter = ref.watch(insightsFilterProvider);
  final window = ref.watch(insightsWindowProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  // A month before the previous window lets Fuliza repayments find draws.
  final (entries, journal) = await _filtered(
    ref,
    from: window.before.start.yearMonth.previous.startInstant,
    to: window.now.end.startInstant,
  );
  return SpendingChart.forWindow(
    entries,
    window: window.now,
    previous: window.before,
    today: today,
    moneyIn: filter.moneyIn,
    journal: journal,
  );
});

/// Category names by id.
final categoryNamesProvider = StreamProvider<Map<int, String>>(
  (ref) => ref
      .watch(categoriesRepositoryProvider)
      .watchAll()
      .map((all) => {for (final c in all) c.id: c.name}),
);

/// What changed in the time filtered against the same days of the time
/// before. Updates as the ledger changes.
final findingsProvider = FutureProvider<List<Finding>>((ref) async {
  ref.watch(ledgerChangesProvider);
  final filter = ref.watch(insightsFilterProvider);
  final window = ref.watch(insightsWindowProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  // A month before the time before lets Fuliza repayments find their draws.
  final (entries, journal) = await _filtered(
    ref,
    from: window.before.start.yearMonth.previous.startInstant,
    to: today.isBefore(window.now.end)
        ? today.addDays(1).startInstant
        : window.now.end.startInstant,
  );
  return findingsFor(
    entries,
    today: today,
    journal: journal,
    window: window.now,
    previous: window.before,
    moneyIn: filter.moneyIn,
  );
});

/// Subcategories by their parent's id, in name order.
final subcategoriesProvider = StreamProvider<Map<int, List<Category>>>(
  (ref) => ref.watch(categoriesRepositoryProvider).watchAll().map((all) {
    final out = <int, List<Category>>{};
    for (final c in all) {
      if (c.parentId case final parent?) (out[parent] ??= []).add(c);
    }
    return out;
  }),
);

/// A top-level category's spending (or money in) by the whole
/// [InsightsFilter] (Insights passes its own): its time, its accounts and
/// money out or in, split by subcategory. Read through the same entries
/// and journal as the chart (DB-9, L1-1), so the slice tapped and the
/// breakdown it opens agree. Updates as the ledger changes.
final categoryBreakdownProvider =
    FutureProvider.family<CategoryBreakdown, (int, InsightsFilter)>((
      ref,
      key,
    ) async {
      final (categoryId, filter) = key;
      ref.watch(ledgerChangesProvider);
      final today = CalendarDate.local(ref.watch(clockProvider)());
      final window = filter.time.window(
        today,
        weekStartsOn: ref.watch(weekStartsOnProvider),
      );
      final previous = filter.time.previous(window);
      // A month before the previous window lets Fuliza repayments find
      // their draws.
      final (entries, journal) = await _filtered(
        ref,
        from: previous.start.yearMonth.previous.startInstant,
        to: window.end.startInstant,
        of: filter,
      );
      return CategoryBreakdown.of(
        entries,
        categoryId: categoryId,
        window: window,
        previous: previous,
        moneyIn: filter.moneyIn,
        journal: journal,
      );
    });

/// The accounts the account filter offers, by name: id and name.
final insightsAccountsProvider = StreamProvider<List<({int id, String name})>>(
  (ref) => ref
      .watch(accountsRepositoryProvider)
      .watchAll()
      .map(
        (list) => [
          for (final a in list)
            if (!a.hidden) (id: a.id, name: a.name),
        ],
      ),
);

/// The month looked back on, when the filter shows one calendar month;
/// null for any other time. Follows the accounts and money out or in.
final monthLookBackProvider = FutureProvider<MonthLookBack?>((ref) async {
  ref.watch(ledgerChangesProvider);
  final filter = ref.watch(insightsFilterProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final month = filter.time.shownMonth(today);
  if (month == null) return null;
  final (entries, journal) = await _filtered(
    ref,
    from: month.addMonths(-2).startInstant,
    to: month.endInstant,
  );
  return MonthLookBack.of(
    entries,
    month: month,
    today: today,
    moneyIn: filter.moneyIn,
    journal: journal,
  );
});

/// The month Insights shows, by spending priority (10): Basic, Secondary,
/// Luxuries, Unclassified and Financial costs, adding up to expenditure.
final priorityBreakdownProvider = FutureProvider<PriorityBreakdown>((
  ref,
) async {
  ref.watch(ledgerChangesProvider);
  ref.watch(priorityRulesChangesProvider);
  final month = (await ref.watch(insightsSummaryProvider.future)).current.month;
  final (entries, journal) = await _filtered(
    ref,
    from: month.addMonths(-1).startInstant,
    to: month.endInstant,
  );
  return PriorityBreakdown.of(
    entries,
    rules: PriorityRules(await ref.watch(prioritiesRepositoryProvider).all()),
    from: month.startInstant,
    to: month.endInstant,
    journal: journal,
  );
});

/// Fires when a priority rule changes.
final priorityRulesChangesProvider = StreamProvider<int>(
  (ref) => ref
      .watch(prioritiesRepositoryProvider)
      .watchAll()
      .map((rows) => rows.length),
);
