import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/provider_reader.dart';
import '../../../core/time/clock.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/mappers/category_mappers.dart';
import '../../../data/repositories/categories_repository.dart';
import '../../../data/repositories/debts_repository.dart';
import '../../../data/repositories/journal_repository.dart';
import '../../../data/repositories/payday_repository.dart';
import '../../../data/repositories/plan_payments_repository.dart';
import '../../../data/repositories/plan_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/categories/category_info.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/plan/month_plan.dart';
import '../../../domain/plan/month_snapshot.dart';
import '../../../domain/plan/payday.dart';
import '../../../domain/plan/plan_groups.dart';
import '../../../domain/plan/plan_inputs.dart' as plan;
import '../../../domain/plan/surplus_split.dart';
import '../../../domain/time/calendar.dart';
import '../../debts/application/debts_overview_provider.dart';
import '../../home/application/cash_flow_forecast_provider.dart';
import '../../home/application/safe_to_spend_provider.dart';
import 'month_close.dart';

/// Today's month in Nairobi.
final currentMonthProvider = Provider<YearMonth>(
  (ref) => YearMonth.local(ref.watch(clockProvider)()),
);

/// The month Plan is showing; starts on the current month.
class PlanMonth extends Notifier<YearMonth> {
  @override
  YearMonth build() => ref.watch(currentMonthProvider);

  void show(YearMonth month) => state = month;
}

final planMonthProvider = NotifierProvider<PlanMonth, YearMonth>(PlanMonth.new);

/// Freezes every month that ended since the last snapshot, carrying unpaid
/// bills forward as arrears, then takes arrears for bills that turn out to
/// have been paid out of the next month's plan: money can reach a closed
/// month after it was frozen (see [settleCarriedArrears]).
///
/// A job (`LedgerJobs`): it runs when the app opens a space, after messages
/// are read and after each change to the ledger, never while Plan reads
/// (DB-17). Plan shows what is stored and follows the snapshots and
/// arrears it writes. Running it again changes nothing.
Future<void> keepMonthsClosed(ProviderReader read) async {
  final repository = read(planRepositoryProvider);
  final first = await repository.firstPlanMonth();
  if (first == null) return;
  final transactions = read(transactionsRepositoryProvider);
  final payments = read(planPaymentsRepositoryProvider);
  await closeFinishedMonths(
    plan: repository,
    transactions: transactions,
    firstMonth: first,
    now: read(clockProvider)(),
    journal: await readJournalNow(read),
    markedPaid: payments.markedPaid,
  );
  final journal = await readJournalNow(read);
  // All of it or none: an arrear lowered in one month changes the next.
  await read(appDatabaseProvider).transaction(
    () => settleCarriedArrears(
      plan: repository,
      transactions: transactions,
      journal: journal,
      markedPaid: payments.markedPaid,
    ),
  );
}

/// Matches bills marked paid to the transactions that turned up for them
/// (see [PlanPaymentsRepository.matchWaiting]). A job (`LedgerJobs`), never
/// run while Plan reads (DB-17).
Future<void> matchMarkedPaid(ProviderReader read) =>
    read(planPaymentsRepositoryProvider).matchWaiting();

/// Every category, by name, for labels and the bill form.
final planCategoriesProvider = StreamProvider<List<Category>>(
  (ref) => ref.watch(categoriesRepositoryProvider).watchAll(),
);

/// The categories as Plan's screens see them, for a budget's parts.
final planCategoryInfosProvider = Provider<List<CategoryInfo>>(
  (ref) => [
    for (final c
        in ref.watch(planCategoriesProvider).value ?? const <Category>[])
      c.toInfo(),
  ],
);

/// A new part's name is another category's ([PlanActions.addPart]).
typedef PartNameTaken = CategoryNameTaken;

/// One month of Plan: the plan against actuals, its groups and surplus, and
/// the frozen results once the month is closed.
class PlanView {
  const PlanView({
    required this.review,
    required this.groups,
    required this.surplus,
    required this.debtShareBasisPoints,
    required this.hasDebt,
    this.snapshot,
    this.markedPaid = const [],
    this.possibleDuplicates = const {},
    this.openGuesses = const {},
    this.leftOver = const {},
  });

  /// Budgets whose overspend was left as it is this month ("Leave it"):
  /// still over and on record, with no offer to cover it.
  final Set<int> leftOver;

  /// Bills marked paid without a transaction, due this month (mockup 17).
  final List<PlanPayment> markedPaid;

  /// Final marked payments whose transaction turned up anyway: payment id
  /// to transaction id. The transaction counts; the mark does not.
  final Map<int, int> possibleDuplicates;

  /// Marked payments with a guessed duplicate whose "same payment?"
  /// question is open: payment id to transaction id. The mark counts and
  /// the guess is held out of its category until the person answers
  /// (DB-20).
  final Map<int, int> openGuesses;

  final MonthReview review;
  final List<PlanGroupTotal> groups;
  final SurplusSplit surplus;
  final int debtShareBasisPoints;
  final bool hasDebt;

  /// Set when the month is closed; its figures are what Plan shows then.
  final MonthSnapshot? snapshot;

  MonthPlan get plan => review.plan;

  bool get isClosed => snapshot != null;

  /// Category rows to show: frozen results for a closed month, live
  /// progress otherwise.
  ///
  /// Only categories the person planned something in are rows: a spending
  /// category is never a plan item on its own, so spending with no plan
  /// line (and a frozen row with nothing planned, which month close stored
  /// for such spending) is left out. Stored snapshots are not changed; a
  /// frozen row is told apart by its planned amount, since a snapshot keeps
  /// no lines and only a person's own lines give a category a plan.
  List<CategoryRow> get categoryRows {
    final frozen = snapshot;
    if (frozen == null) {
      return [
        for (final c in review.categories)
          if (c.lines.isNotEmpty)
            CategoryRow(
              categoryId: c.categoryId,
              plannedMinor: c.plannedMinor,
              actualMinor: c.actualMinor,
              status: c.status,
            ),
      ];
    }
    return [
      for (final c in frozen.categories)
        if (c.plannedMinor > 0)
          CategoryRow(
            categoryId: c.categoryId,
            plannedMinor: c.plannedMinor,
            actualMinor: c.actualMinor,
            status: c.actualMinor > c.plannedMinor
                ? PlanStatus.over
                : c.actualMinor >= c.plannedMinor
                ? PlanStatus.done
                : PlanStatus.inProgress,
          ),
    ];
  }
}

/// One line of the by-category list.
class CategoryRow {
  const CategoryRow({
    required this.categoryId,
    required this.plannedMinor,
    required this.actualMinor,
    required this.status,
  });

  final int? categoryId;
  final int plannedMinor;
  final int actualMinor;
  final PlanStatus status;
}

final planViewProvider = FutureProvider.family<PlanView, YearMonth>((
  ref,
  month,
) async {
  // Spent and paid follow every change to the ledger.
  ref.watch(ledgerChangesProvider);
  final repository = ref.watch(planRepositoryProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final plan = await repository.monthPlan(month);
  final entries = await ref
      .watch(transactionsRepositoryProvider)
      .categoryEntries(from: month.startInstant, to: month.endInstant);
  // Bills marked paid: a payment whose message has come counts once, as
  // that transaction, matched or still to be matched by `LedgerJobs`.
  // Reading Plan matches nothing (DB-17).
  final payments = ref.watch(planPaymentsRepositoryProvider);
  final (matches: _, :duplicates) = await payments.lookWaiting();
  final marked = await payments.inMonth(month);
  // Only a match on proof takes a mark's place: while a likely duplicate's
  // question is open the mark counts and the guess is held out (DB-20).
  final markedPaid = await payments.markedPaid(plan);
  final review = MonthReview.of(
    plan,
    entries,
    journal: await readJournal(ref),
    markedPaidMinor: markedPaid.byCategory,
    heldOut: markedPaid.heldOut,
  );
  final debts = await ref.watch(debtsRepositoryProvider).debts(today: today);
  final hasDebt =
      debts.any((d) => d.balanceMinor > 0) ||
      (plan.plannedByType[CategoryType.debt] ?? 0) > 0;
  final share = await repository.surplusDebtShareBasisPoints();

  return PlanView(
    review: review,
    groups: plannedGroups(plan),
    surplus: SurplusSplit.of(
      expectedIncomeMinor: plan.expectedIncomeMinor,
      plannedOutgoingMinor: plan.plannedOutgoingMinor,
      hasDebt: hasDebt,
      debtShareBasisPoints: share,
    ),
    debtShareBasisPoints: share,
    hasDebt: hasDebt,
    snapshot: await repository.snapshot(month),
    markedPaid: marked,
    possibleDuplicates: duplicates,
    openGuesses: await payments.openGuesses(),
    leftOver: await repository.leftOver(month),
  );
});

/// One month of a budget's history: what it planned and what was spent,
/// as Plan showed that month (frozen once closed).
class BudgetMonth {
  const BudgetMonth({
    required this.month,
    required this.plannedMinor,
    required this.actualMinor,
  });

  final YearMonth month;
  final int plannedMinor;
  final int actualMinor;
}

/// A change to a budget in a month: a line's amount revised, or money
/// moved in or out. [changeMinor] is what it did to the budget.
class BudgetChange {
  const BudgetChange({
    required this.at,
    required this.changeMinor,
    this.movedWithCategoryId,
  });

  final DateTime at;
  final int changeMinor;

  /// The other budget, for a move.
  final int? movedWithCategoryId;
}

/// Budget [categoryId]'s history up to [month]: the six months before it,
/// newest first, each as Plan showed it (months with nothing planned in
/// it are left out), and [month]'s changes, oldest first.
typedef BudgetHistory = ({
  List<BudgetMonth> months,
  List<BudgetChange> changes,
});

final budgetHistoryProvider =
    FutureProvider.family<BudgetHistory, (YearMonth, int)>((ref, key) async {
      final (month, categoryId) = key;
      final repository = ref.watch(planRepositoryProvider);
      final first = await repository.firstPlanMonth();
      final months = <BudgetMonth>[];
      for (var m = month.previous, i = 0; i < 6; m = m.previous, i++) {
        if (first == null || m.compareTo(first) < 0) break;
        final view = await ref.watch(planViewProvider(m).future);
        final row = view.categoryRows
            .where((r) => r.categoryId == categoryId)
            .firstOrNull;
        if (row == null) continue;
        months.add(
          BudgetMonth(
            month: m,
            plannedMinor: row.plannedMinor,
            actualMinor: row.actualMinor,
          ),
        );
      }
      final view = await ref.watch(planViewProvider(month).future);
      final changes = <BudgetChange>[
        for (final r in await repository.revisions(month))
          if (r.categoryId == categoryId && r.amountMinor != r.previousMinor)
            BudgetChange(
              at: r.revisedAt,
              changeMinor: r.amountMinor - r.previousMinor,
            ),
        for (final m in view.plan.moves)
          if (m.toCategoryId == categoryId)
            BudgetChange(
              at: m.movedAt ?? month.startInstant,
              changeMinor: m.amountMinor,
              movedWithCategoryId: m.fromCategoryId,
            )
          else if (m.fromCategoryId == categoryId)
            BudgetChange(
              at: m.movedAt ?? month.startInstant,
              changeMinor: -m.amountMinor,
              movedWithCategoryId: m.toCategoryId,
            ),
      ]..sort((a, b) => a.at.compareTo(b.at));
      return (months: months, changes: changes);
    });

/// What was left of budget [categoryId] the month before [month], for a
/// budget that rolls over; zero when it was used up or overspent. Shown
/// only: it adds to no plan, so safe-to-spend stays the same.
final planCarryProvider = FutureProvider.family<int, (YearMonth, int)>((
  ref,
  key,
) async {
  final (month, categoryId) = key;
  final before = await ref.watch(planViewProvider(month.previous).future);
  for (final row in before.categoryRows) {
    if (row.categoryId == categoryId) {
      final left = row.plannedMinor - row.actualMinor;
      return left > 0 ? left : 0;
    }
  }
  return 0;
});

/// Where each category's money went in a month, and in the month before,
/// for Plan's budget rows. Read only when a row opens or a group expands,
/// so Plan itself stays as quick as before.
class PlanPayees {
  const PlanPayees({
    required this.now,
    required this.before,
    this.subcategories = const {},
  });

  final Map<int?, List<PayeeSpend>> now;
  final Map<int?, List<PayeeSpend>> before;

  /// What each subcategory spent this month, for a budget's parts.
  final Map<int, int> subcategories;

  /// What [name] took from [categoryId] the month before; null if nothing.
  PayeeSpend? beforeOf(int? categoryId, String name) =>
      before[categoryId]?.where((p) => p.name == name).firstOrNull;
}

final planPayeesProvider = FutureProvider.family<PlanPayees, YearMonth>((
  ref,
  month,
) async {
  ref.watch(ledgerChangesProvider);
  final transactions = ref.watch(transactionsRepositoryProvider);
  final journal = await readJournal(ref);
  final previous = month.previous;
  final entries = await transactions.categoryEntries(
    from: previous.startInstant,
    to: month.endInstant,
  );
  return PlanPayees(
    now: payeeSpending(month, entries, journal: journal),
    before: payeeSpending(previous, entries, journal: journal),
    subcategories: subcategorySpending(month, entries, journal: journal),
  );
});

/// This month's payday and its proposed checklist, with what is ticked.
class PaydayProposal {
  const PaydayProposal({
    required this.month,
    required this.payday,
    required this.checklist,
    required this.ticked,
    required this.isDismissed,
  });

  final YearMonth month;
  final Payday payday;
  final PaydayChecklist checklist;
  final Set<String> ticked;
  final bool isDismissed;

  bool get isComplete => checklist.isComplete(ticked);

  /// Whether the payday rests only on inferred money in (audit N01): the
  /// person must confirm it is salary before the checklist is offered.
  bool get needsConfirmation => payday.needsConfirmation;

  /// Inflows that look like salary but were not filed as such.
  List<LedgerEntry> get candidates => payday.candidates;

  /// Whether to offer the checklist on Plan and Home. Never on an inferred
  /// payday: a loan or a large transfer must not start a payday cycle.
  bool get shouldOffer =>
      !needsConfirmation &&
      !isDismissed &&
      !isComplete &&
      checklist.tasks.isNotEmpty;
}

/// The payday autopilot: null outside the days after this month's payday.
final paydayProvider = FutureProvider<PaydayProposal?>((ref) async {
  ref.watch(ledgerChangesProvider);
  final now = ref.watch(clockProvider)();
  final today = CalendarDate.local(now);
  final month = today.yearMonth;
  final repository = ref.watch(planRepositoryProvider);
  final plan = await repository.monthPlan(month);
  final entries = await ref
      .watch(transactionsRepositoryProvider)
      .categoryEntries(
        from: month.startInstant,
        to: today.addDays(1).startInstant,
      );
  final payday = detectPayday(plan: plan, entries: entries, today: today);
  if (payday == null) return null;

  final debtsRepository = ref.watch(debtsRepositoryProvider);
  final preference = await ref.watch(debtPreferenceProvider.future);
  final marked = await ref
      .watch(planPaymentsRepositoryProvider)
      .markedPaid(plan);
  final checklist = PaydayChecklist.propose(
    review: MonthReview.of(
      plan,
      entries,
      journal: await readJournal(ref),
      markedPaidMinor: marked.byCategory,
      heldOut: marked.heldOut,
    ),
    incomeMinor: payday.amountMinor,
    debts: await debtsRepository.debts(today: today),
    strategy: preference.strategy,
    customOrder: preference.customOrder,
    debtShareBasisPoints: await repository.surplusDebtShareBasisPoints(),
  );
  final store = ref.watch(paydayRepositoryProvider);
  return PaydayProposal(
    month: month,
    payday: payday,
    checklist: checklist,
    ticked: await store.ticked(month),
    isDismissed: await store.isDismissed(month),
  );
});

/// Reloads everything that reads the plan after an edit.
void refreshPlan(WidgetRef ref) {
  ref.invalidate(planViewProvider);
  ref.invalidate(paydayProvider);
  ref.invalidate(safeToSpendTodayProvider);
  ref.invalidate(cashFlowForecastProvider);
}

/// [refreshPlan] on [container], for a step that outlives its screen or
/// sheet, such as Undo on a note.
void refreshPlanIn(ProviderContainer container) {
  container
    ..invalidate(planViewProvider)
    ..invalidate(paydayProvider)
    ..invalidate(safeToSpendTodayProvider)
    ..invalidate(cashFlowForecastProvider);
}

/// What the person does with the plan and the payday checklist. Each is
/// the repository's own step (see [PlanRepository] and [PaydayRepository]);
/// the screens ask for it here, and reload with [refreshPlan] after.
/// The one-off line [PlanActions.changeTotal] keeps a month's change to a
/// budget's total in.
const extraLineName = 'Extra this month';

class PlanActions {
  PlanActions(this._ref);

  final Ref _ref;

  PlanRepository get _plan => _ref.read(planRepositoryProvider);

  /// Recurring bill [id], to edit; null when it is gone.
  Future<plan.RecurringBill?> recurringBill(int id) => _plan.recurringBill(id);

  /// Adds a starter budget: [amountMinor] a month from [month], watching
  /// the seeded category [categoryKey] (none when it is gone). Its id.
  Future<int> addStarterBudget({
    required String name,
    required String categoryKey,
    required int amountMinor,
    required YearMonth month,
  }) async {
    final category = await _ref
        .read(categoriesRepositoryProvider)
        .byKey(categoryKey);
    return saveRecurring(
      name: name,
      categoryId: category?.id,
      amountMinor: amountMinor,
      frequency: RecurrenceFrequency.monthly,
      startDate: month.firstDay,
    );
  }

  /// Adds a recurring bill, or updates the one with [id]; its id.
  /// Planning in an archived budget brings it back.
  Future<int> saveRecurring({
    int? id,
    required String name,
    required int? categoryId,
    required int amountMinor,
    required RecurrenceFrequency frequency,
    required CalendarDate startDate,
    CalendarDate? endDate,
  }) async {
    if (categoryId != null) await _plan.restoreBudgetsOf(categoryId);
    return _plan.saveRecurring(
      id: id,
      name: name,
      categoryId: categoryId,
      amountMinor: amountMinor,
      frequency: frequency,
      startDate: startDate,
      endDate: endDate,
    );
  }

  /// Gives recurring bill [id] palette key [colour] on the bills calendar;
  /// null for the default.
  Future<void> setRecurringColour(int id, String? colour) =>
      _plan.setRecurringColour(id, colour);

  /// Stops recurring bill [id] from [from] onwards.
  Future<void> stopRecurring(int id, {required YearMonth from}) =>
      _plan.stopRecurring(id, from: from);

  /// Adds a one-off or arrear, or updates the one with the item's id; its
  /// id. Planning in an archived budget brings it back.
  Future<int> saveBudgetItem(plan.BudgetItem item) async {
    final category = item.categoryId;
    if (category != null) await _plan.restoreBudgetsOf(category);
    return _plan.saveBudgetItem(item);
  }

  /// Deletes one-off or arrear [id].
  Future<void> deleteBudgetItem(int id) => _plan.deleteBudgetItem(id);

  /// Changes budget [categoryId]'s total for [month] only, from
  /// [plannedMinor] to [totalMinor], through one one-off line named
  /// [extraLineName]: raising adds to it, lowering takes from it. Its
  /// other lines are not changed, so the change never reaches another
  /// month. False when lowering would need more than that line holds:
  /// a lower total then means editing the budget's own lines.
  Future<bool> changeTotal({
    required YearMonth month,
    required int categoryId,
    required int plannedMinor,
    required int totalMinor,
    required List<PlanLine> lines,
  }) async {
    final change = totalMinor - plannedMinor;
    if (change == 0) return true;
    final extra = lines
        .where(
          (l) =>
              l.source == PlanLineSource.oneOff &&
              l.name == extraLineName &&
              l.categoryId == categoryId &&
              l.sourceId != null,
        )
        .firstOrNull;
    final now = extra?.amountMinor ?? 0;
    final next = now + change;
    if (next < 0) return false;
    if (next == 0) {
      await _plan.deleteBudgetItem(extra!.sourceId!);
      return true;
    }
    await saveBudgetItem(
      plan.BudgetItem(
        id: extra?.sourceId,
        month: month,
        name: extraLineName,
        categoryId: categoryId,
        amountMinor: next,
        kind: BudgetItemKind.oneOff,
        isPaid: extra?.isMarkedPaid ?? false,
      ),
    );
    return true;
  }

  /// Budgets left over in [month] ("Leave it").
  Future<Set<int>> leftOver(YearMonth month) => _plan.leftOver(month);

  /// Leaves [categoryId]'s overspend in [month] as it is, or not.
  Future<void> setLeftOver(
    YearMonth month,
    int categoryId, {
    required bool on,
  }) => _plan.setLeftOver(month, categoryId, on: on);

  /// Moves money between two day-to-day budgets for [month] only; the
  /// move's id, for undo.
  Future<int> moveBetweenBudgets({
    required YearMonth month,
    required int fromCategoryId,
    required int toCategoryId,
    required int amountMinor,
  }) => _plan.moveBetweenBudgets(
    month: month,
    fromCategoryId: fromCategoryId,
    toCategoryId: toCategoryId,
    amountMinor: amountMinor,
  );

  /// Undoes move [id]; its row is kept.
  Future<void> undoMove(int id) => _plan.undoMove(id);

  /// Sets a part of a day-to-day budget from [month] on; its id.
  Future<int> savePart({
    int? id,
    required int categoryId,
    required int amountMinor,
    required YearMonth month,
  }) => _plan.savePart(
    id: id,
    categoryId: categoryId,
    amountMinor: amountMinor,
    month: month,
  );

  /// Adds a part named [name] to day-to-day budget [budgetId] from
  /// [month] on: a new subcategory of it, or the one of that name. Throws
  /// [PartNameTaken] when another category has the name.
  Future<int> addPart({
    required int budgetId,
    required String name,
    required int amountMinor,
    required YearMonth month,
  }) async {
    final sub = await _ref
        .read(categoriesRepositoryProvider)
        .create(
          name: name,
          type: CategoryType.expense,
          isDailySpending: true,
          parentId: budgetId,
        );
    return _plan.savePart(
      categoryId: sub,
      amountMinor: amountMinor,
      month: month,
    );
  }

  /// Ends part [id] before [from].
  Future<void> removePart(int id, {required YearMonth from}) =>
      _plan.removePart(id, from: from);

  /// Archives day-to-day budget [categoryId] from [month] on; the archive's
  /// id, for undo.
  Future<int> archiveBudget({
    required int categoryId,
    required YearMonth month,
  }) => _plan.archiveBudget(categoryId: categoryId, month: month);

  /// Restores archive [id].
  Future<void> restoreBudget(int id) => _plan.restoreBudget(id);

  /// Turns rollover on or off for a day-to-day budget from [month] on.
  Future<void> setRollover({
    required int categoryId,
    required YearMonth month,
    required bool on,
  }) => _plan.setRollover(categoryId: categoryId, month: month, on: on);

  /// The share of a surplus that goes to debt, in basis points.
  Future<void> setSurplusDebtShareBasisPoints(int basisPoints) =>
      _plan.setSurplusDebtShareBasisPoints(basisPoints);

  /// Ticks payday task [taskKey] in [month] on or off.
  Future<void> setPaydayTicked(
    YearMonth month,
    String taskKey, {
    required bool done,
  }) => _ref.read(paydayRepositoryProvider).setTicked(month, taskKey, done);

  /// "Hide until next payday" for [month].
  Future<void> dismissPayday(YearMonth month) =>
      _ref.read(paydayRepositoryProvider).dismiss(month);
}

final planActionsProvider = Provider<PlanActions>(PlanActions.new);
