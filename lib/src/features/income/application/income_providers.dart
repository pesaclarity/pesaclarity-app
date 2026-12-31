import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/debts_repository.dart';
import '../../../data/repositories/journal_repository.dart';
import '../../../data/repositories/plan_payments_repository.dart';
import '../../../data/repositories/plan_repository.dart';
import '../../../data/repositories/purpose_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/budget/my_plan.dart';
import '../../../domain/budget/safe_to_spend.dart';
import '../../../domain/budget/until_next_money.dart';
import '../../../domain/debts/instalments_due.dart';
import '../../../domain/forecast/cash_flow_forecast.dart';
import '../../../domain/income/income_pattern.dart';
import '../../../domain/income/income_sources.dart';
import '../../../domain/income/make_it_last.dart';
import '../../../domain/income/money_purpose.dart';
import '../../../domain/income/payday.dart';
import '../../../domain/income/payday_rule.dart';
import '../../../domain/income/week_by_week.dart';
import '../../../domain/ledger/balances.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/ledger/ledger_role.dart';
import '../../../domain/ledger/on_hand.dart';
import '../../../domain/plan/month_plan.dart';
import '../../../domain/time/calendar.dart';
import '../../balances/application/balances_providers.dart';
import '../../settings/application/week_start_provider.dart';
import 'my_plan_providers.dart';

/// How money usually comes to the person, as they answered at setup.
class IncomeSourcesController extends AsyncNotifier<IncomeSources> {
  static const settingsKey = 'income.sources';

  @override
  Future<IncomeSources> build() async => IncomeSources.fromJson(
    await ref.watch(appSettingsRepositoryProvider).readJson(settingsKey),
  );

  /// Saves [picked]; a failed write throws and changes nothing.
  Future<void> choose(Set<IncomeSource> picked) async {
    final sources = IncomeSources(picked);
    await ref
        .read(appSettingsRepositoryProvider)
        .writeJson(settingsKey, sources.toJson());
    if (state.isLoading) {
      // The read still under way would bring back what was there before:
      // read again, which finds what was just saved.
      ref.invalidateSelf();
    } else {
      state = AsyncData(sources);
    }
  }
}

/// Settings › Payday: how the person is paid (mockup 27). Null, the
/// default, learns it from messages. Kept with the open space.
class PaydayRuleController extends AsyncNotifier<PaydayRule?> {
  static const settingsKey = 'income.paydayRule';

  @override
  Future<PaydayRule?> build() async => PaydayRule.fromJson(
    await ref.watch(appSettingsRepositoryProvider).readJson(settingsKey),
  );

  /// Saves [rule], or goes back to messages for null. A failed write
  /// throws and changes nothing.
  Future<void> use(PaydayRule? rule) async {
    await ref
        .read(appSettingsRepositoryProvider)
        .writeJson(settingsKey, rule?.toJson() ?? const {});
    state = AsyncData(rule);
  }
}

final paydayRuleProvider =
    AsyncNotifierProvider<PaydayRuleController, PaydayRule?>(
      PaydayRuleController.new,
    );

/// The daily amount chosen to make the latest money last.
class MakeItLastController extends AsyncNotifier<MakeItLastPin?> {
  static const settingsKey = 'income.makeItLast';

  @override
  Future<MakeItLastPin?> build() async => MakeItLastPin.fromJson(
    await ref.watch(appSettingsRepositoryProvider).readJson(settingsKey),
  );

  Future<void> use(MakeItLastPin pin) async {
    await ref
        .read(appSettingsRepositoryProvider)
        .writeJson(settingsKey, pin.toJson());
    state = AsyncData(pin);
  }
}

/// The fund: money set aside in good weeks for lean ones.
class RainyDayFundController extends AsyncNotifier<RainyDayFund> {
  static const settingsKey = 'income.rainyDayFund';

  @override
  Future<RainyDayFund> build() async => RainyDayFund.fromJson(
    await ref.watch(appSettingsRepositoryProvider).readJson(settingsKey),
  );

  /// Puts [amountMinor] in (positive) or takes it out (negative) today.
  Future<void> move(int amountMinor) async {
    final today = CalendarDate.local(ref.read(clockProvider)());
    final current = await future;
    final next = current.withMove(
      RainyDayMove(on: today, amountMinor: amountMinor),
    );
    await ref
        .read(appSettingsRepositoryProvider)
        .writeJson(settingsKey, next.toJson());
    state = AsyncData(next);
  }
}

final rainyDayFundProvider =
    AsyncNotifierProvider<RainyDayFundController, RainyDayFund>(
      RainyDayFundController.new,
    );

/// The entries with time in `[from, to)` on day-to-day accounts. Money on a
/// savings account (SACCO or money market) is left out: interest there is
/// income, but it is not money arriving that the days ahead can spend.
Future<List<LedgerEntry>> _dayToDayEntries(
  Ref ref, {
  required DateTime from,
  required DateTime to,
}) => ref
    .watch(transactionsRepositoryProvider)
    .categoryEntries(from: from, to: to, dayToDayOnly: true);

/// This week against a usual one, with the fund. Savings accounts are left
/// out (see [_dayToDayEntries]).
final weekByWeekProvider = FutureProvider<WeekByWeek>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final weekStartsOn = ref.watch(weekStartsOnProvider);
  final from = weekStartOf(today, weekStartsOn).addDays(-7 * usualWeeksCount);
  final entries = await _dayToDayEntries(
    ref,
    from: from.addDays(-incomePatternDays).startInstant,
    to: today.addDays(1).startInstant,
  );
  return WeekByWeek.of(
    entries,
    today: today,
    fund: await ref.watch(rainyDayFundProvider.future),
    journal: await readJournal(ref),
    weekStartsOn: weekStartsOn,
  );
});

final makeItLastProvider =
    AsyncNotifierProvider<MakeItLastController, MakeItLastPin?>(
      MakeItLastController.new,
    );

/// The newest money that arrived as income, from the last
/// [incomePatternDays]. Interest on a savings account is not an arrival.
final latestArrivalProvider = FutureProvider<LedgerEntry?>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final entries = await _dayToDayEntries(
    ref,
    from: today.addDays(-incomePatternDays).startInstant,
    to: today.addDays(1).startInstant,
  );
  LedgerEntry? latest;
  for (final e in entries) {
    final role = roleOf(e);
    if (role != LedgerRole.income && role != LedgerRole.awaitingPayee) {
      continue;
    }
    if (latest == null || !e.occurredAt.isBefore(latest.occurredAt)) {
      latest = e;
    }
  }
  return latest;
});

final incomeSourcesProvider =
    AsyncNotifierProvider<IncomeSourcesController, IncomeSources>(
      IncomeSourcesController.new,
    );

/// The pattern of money arriving, learnt from the last [incomePatternDays]
/// on day-to-day accounts.
final incomePatternProvider = FutureProvider<IncomePattern>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final entries = await _dayToDayEntries(
    ref,
    from: today.addDays(-incomePatternDays).startInstant,
    to: today.addDays(1).startInstant,
  );
  return IncomePattern.of(entries, today: today);
});

/// Money in on day-to-day accounts over the last [incomePatternDays].
final _paydayHistoryProvider = FutureProvider<List<LedgerEntry>>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  return _dayToDayEntries(
    ref,
    from: today.addDays(-incomePatternDays).startInstant,
    to: today.addDays(1).startInstant,
  );
});

/// The main regular payday as learnt from messages, whatever the rule in
/// Settings › Payday; null without a regular income.
final learntPaydayProvider = FutureProvider<Payday?>((ref) async {
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final entries = await ref.watch(_paydayHistoryProvider.future);
  return Payday.of(entries, today: today);
});

/// The payday in force: by the rule in Settings › Payday when one is set,
/// otherwise learnt from messages ([learntPaydayProvider]).
final paydayProvider = FutureProvider<Payday?>((ref) async {
  final rule = await ref.watch(paydayRuleProvider.future);
  if (rule == null) return ref.watch(learntPaydayProvider.future);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final entries = await ref.watch(_paydayHistoryProvider.future);
  return paydayFor(rule, entries, today: today);
});

/// How far back [payCyclesProvider] steps.
const payCyclesLookBackDays = 365;

/// The pay cycle in force and the ones before it, newest first, for
/// stepping a cycle at a time. The first is today's: from [paydayProvider]
/// to the day before the next payday, as Safe to spend's [payCycleOf].
/// Empty without a regular payday.
final payCyclesProvider = FutureProvider<List<PayCycle>>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final current = payCycleOf(
    await ref.watch(paydayProvider.future),
    today: today,
  );
  if (current == null) return const [];
  final since = today.addDays(-payCyclesLookBackDays);
  final entries = await _dayToDayEntries(
    ref,
    from: since.addDays(-incomePatternDays).startInstant,
    to: today.addDays(1).startInstant,
  );
  return payCyclesTo(
    current,
    await ref.watch(paydayRuleProvider.future),
    entries,
    since: since,
  );
});

/// How the plan finds the next money for these [sources] and [pattern].
/// A main [payday] is a rhythm to plan until, whatever other money arrives
/// between paydays.
NextMoneyBasis nextMoneyBasis(
  IncomeSources sources,
  IncomePattern pattern, {
  Payday? payday,
}) {
  if (sources.irregular) return NextMoneyBasis.rolling;
  if (sources.noDate) return NextMoneyBasis.noDate;
  return payday != null || pattern.steady
      ? NextMoneyBasis.rhythm
      : NextMoneyBasis.rolling;
}

/// Whether Home shows the monthly safe to spend: a salary alone (or no
/// answer yet) and a day-to-day budget in Plan.
bool monthlyPlanFits(IncomeSources sources, {required bool hasBudget}) =>
    hasBudget && (sources.salaryOnly || !sources.answered);

/// What the plan reads from the ledger: day-to-day accounts, the entries
/// since the earliest of their opening and the windows behind the pace and
/// protected spend, and this month's plan. Null without day-to-day accounts.
class PlanHistory {
  const PlanHistory({
    required this.today,
    required this.accounts,
    required this.opened,
    required this.entries,
    required this.plan,
  });

  final CalendarDate today;
  final List<AccountOpening> accounts;
  final CalendarDate opened;
  final List<LedgerEntry> entries;
  final MonthPlan plan;

  /// Bills' categories: those Plan schedules.
  Set<int> get billCategoryIds => scheduledCategoryIds(plan);

  /// The pace learnt from spending, before My plan.
  SpendingPace get learntPace => SpendingPace.fromHistory(
    entries,
    today: today,
    scheduledCategoryIds: billCategoryIds,
    historyFrom: opened,
  );

  /// The usual daily spend in every category spent in, bills left out.
  Map<int, int> get usualDaily => usualDailySpend(
    entries,
    today: today,
    categoryIds: {
      for (final e in entries)
        if (e.categoryId case final id? when !billCategoryIds.contains(id)) id,
    },
    historyFrom: opened,
  );
}

final planHistoryProvider = FutureProvider<PlanHistory?>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final found = await dayToDayOpenings(ref.watch(accountsRepositoryProvider));
  if (found == null) return null;
  final (:accounts, :opened) = found;
  final windowStart = today.addDays(-protectWindowDays).startInstant;
  final entries = await ref
      .watch(transactionsRepositoryProvider)
      .categoryEntries(
        from: opened.isBefore(windowStart) ? opened : windowStart,
        to: today.addDays(1).startInstant,
      );
  return PlanHistory(
    today: today,
    accounts: accounts,
    opened: CalendarDate.local(opened),
    entries: entries,
    plan: await ref.watch(planRepositoryProvider).monthPlan(today.yearMonth),
  );
});

/// [month]'s scheduled flows from [today], with its bills marked paid.
Future<List<ScheduledFlow>> _scheduledFlowsIn(
  PlanRepository plans,
  PlanPaymentsRepository payments,
  YearMonth month,
  Iterable<LedgerEntry> entries,
  CalendarDate today, {
  Set<int> stillIn = const {},
}) async {
  final plan = await plans.monthPlan(month);
  final marked = await payments.markedPaid(plan, stillIn: stillIn);
  return scheduledFlows(
    plan,
    entries,
    today: today,
    markedPaidMinor: marked.byCategory,
    heldOut: marked.heldOut,
    placements: marked.placements,
  );
}

/// The bills still to pay from [history]'s today until [horizon], soonest
/// first: the plan's bills not yet paid or marked paid, in this month and
/// the months up to [horizon], as Coming up on Home shows them. What Until
/// next money and the monthly Safe to spend set aside (audit SB-1).
Future<List<BillDue>> _billsDueBefore(
  Ref ref,
  PlanHistory history,
  CalendarDate horizon,
) async {
  final today = history.today;
  final entries = history.entries;
  final plans = ref.watch(planRepositoryProvider);
  // A bill marked paid without a transaction is not still to pay, unless
  // the money is still in a day-to-day account's balance (SB-12).
  final payments = ref.watch(planPaymentsRepositoryProvider);
  final stillIn = {for (final a in history.accounts) a.id};
  final marked = await payments.markedPaid(history.plan, stillIn: stillIn);
  return [
    // This month's one-offs and arrears with no due date are due any day,
    // so they are set aside now, not on the month's last day after the
    // next money has come (SB-7).
    for (final f in scheduledFlows(
      history.plan,
      entries,
      today: today,
      markedPaidMinor: marked.byCategory,
      heldOut: marked.heldOut,
      placements: marked.placements,
    ))
      if (!f.isIncome && (f.anyDay || f.date.isBefore(horizon)))
        BillDue(
          name: f.name,
          due: f.anyDay ? today : f.date,
          amountMinor: f.amountMinor,
        ),
    for (final f in [
      // The days planned can run past month end: the months after have
      // bills due in them too, as Coming up on Home shows.
      for (
        var month = today.yearMonth.next;
        month.firstDay.isBefore(horizon);
        month = month.next
      )
        ...await _scheduledFlowsIn(
          plans,
          payments,
          month,
          entries,
          today,
          stillIn: stillIn,
        ),
    ])
      if (!f.isIncome && f.date.isBefore(horizon))
        BillDue(name: f.name, due: f.date, amountMinor: f.amountMinor),
    // Debt instalments due before then that no bill repays (SB-8).
    ...debtInstalmentsDue(
      await ref.watch(debtsRepositoryProvider).debts(today: today),
      today: today,
      horizon: horizon,
      coveredDebtIds: await plans.debtsWithBills(today),
    ),
  ]..sort((a, b) => a.due.compareTo(b.due));
}

/// The bills still to pay from today until [horizon] (exclusive), summed;
/// null without day-to-day accounts, when they cannot be worked out.
Future<int?> billsDueBeforeMinor(Ref ref, CalendarDate horizon) async {
  final history = await ref.watch(planHistoryProvider.future);
  if (history == null) return null;
  final bills = await _billsDueBefore(ref, history, horizon);
  return bills.fold<int>(0, (sum, b) => sum + b.amountMinor);
}

/// Safe to spend until the next money, from day-to-day accounts. Null
/// without any. My plan's settings set its end, pace and what is protected.
final untilNextMoneyProvider = FutureProvider<UntilNextMoney?>((ref) async {
  final history = await ref.watch(planHistoryProvider.future);
  if (history == null) return null;
  final today = history.today;
  final entries = history.entries;
  final sources = await ref.watch(incomeSourcesProvider.future);
  final pattern = await ref.watch(incomePatternProvider.future);
  final settings = await ref.watch(myPlanProvider.future);
  final scheduledIds = history.billCategoryIds;

  // The main payday sets the next money, as Home's since payday block.
  final payday = await ref.watch(paydayProvider.future);
  final basis = nextMoneyBasis(sources, pattern, payday: payday);
  final next = payday?.nextAfter(today) ?? pattern.nextExpected(today);
  final lastDay = settings.lastDayOn(today);
  final horizon = lastDay != null
      ? lastDay.addDays(1)
      : basis == NextMoneyBasis.rhythm && next != null
      ? next
      : today.addDays(rollingPlanDays);
  final bills = await _billsDueBefore(ref, history, horizon);
  final pin = await ref.watch(makeItLastProvider.future);
  final latest = await ref.watch(latestArrivalProvider.future);
  final spentToday = entries
      .where((e) => e.date == today)
      .fold(0, (sum, e) => sum + paceSpendOf(e, scheduledIds));
  // Home's On hand, one calculation (E13): Fuliza owed comes off M-Pesa,
  // savings accounts, lines not tracked and the rainy day fund and goals
  // kept aside are not counted.
  final onHand = await ref.watch(onHandProvider.future);
  if (onHand == null) return null;
  // An account with no rate is left out of On hand: no daily amount from
  // part of the money, and the accounts named (D-30).
  final withoutRate = onHand.partial
      ? await ref.watch(onHandLeftOutProvider.future)
      : const <LeftOutAccount>[];
  final pace = settings.paceFrom(history.learntPace);

  final result = UntilNextMoney.calculate(
    today: today,
    basis: basis,
    // Money in the rainy day fund stays in the accounts but is not for spending.
    onHandAtStartMinor: onHand.spendableMinor,
    fulizaOwedMinor: onHand.fulizaOwedMinor,
    billsMinor: bills.fold(0, (sum, b) => sum + b.amountMinor),
    bills: bills,
    spentTodayMinor: spentToday,
    paceMinor: dailyPaceMinor(pace),
    usualTodayMinor: pace.on(today),
    historyDays: history.opened.daysUntil(today),
    lastDay: lastDay,
    protectedDailyMinor: protectedDailyMinor(
      history.usualDaily,
      settings.protectedCategoryIds.difference(scheduledIds),
    ),
    nextMoney: next,
    pinnedDailyMinor:
        pin != null && pin.appliesOn(today, latestArrivalId: latest?.id)
        ? pin.dailyMinor
        : null,
    balanceUnknown: !onHand.known,
    withoutRate: withoutRate,
  );
  // Today's daily amount is kept by `keepTodaysDailyAmount`, a job:
  // reading this writes nothing (DB-17).
  return result;
});

/// What My plan shows besides its settings: when money comes in, the
/// learnt pace, each category's usual daily spend, the bills' categories
/// and the plan they make. Null without day-to-day accounts.
class MyPlanView {
  const MyPlanView({
    required this.moneyComesIn,
    required this.learntPace,
    required this.usualDaily,
    required this.billCategoryIds,
    required this.plan,
  });

  final MoneyComesIn moneyComesIn;
  final SpendingPace learntPace;
  final Map<int, int> usualDaily;
  final Set<int> billCategoryIds;
  final UntilNextMoney? plan;
}

final myPlanViewProvider = FutureProvider<MyPlanView?>((ref) async {
  final history = await ref.watch(planHistoryProvider.future);
  if (history == null) return null;
  final today = history.today;
  final pattern = await ref.watch(incomePatternProvider.future);
  final payday = await ref.watch(paydayProvider.future);
  return MyPlanView(
    moneyComesIn: MoneyComesIn.of(
      plan: history.plan,
      basis: nextMoneyBasis(
        await ref.watch(incomeSourcesProvider.future),
        pattern,
        payday: payday,
      ),
      today: today,
      next: payday?.nextAfter(today) ?? pattern.nextExpected(today),
      gapDays: payday?.gapDays ?? pattern.typicalGapDays,
    ),
    learntPace: history.learntPace,
    usualDaily: history.usualDaily,
    billCategoryIds: history.billCategoryIds,
    plan: await ref.watch(untilNextMoneyProvider.future),
  );
});

/// Money in from people whose money has meant different things, waiting to
/// be told what it was: newest first, from the last [incomePatternDays].
final purposeQueueProvider = FutureProvider<List<LedgerEntry>>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final entries = await ref
      .watch(transactionsRepositoryProvider)
      .ledgerEntries(
        from: today.addDays(-incomePatternDays).startInstant,
        to: today.addDays(1).startInstant,
      );
  return [
    for (final e in entries)
      if (e.needsPurpose) e,
  ]..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
});

/// "What was this?": [purpose] for money in [transactionId], and for the
/// payee's next money in too with [alwaysUse].
Future<void> answerPurpose(
  WidgetRef ref,
  int transactionId,
  MoneyPurpose purpose, {
  bool alwaysUse = false,
}) => ref
    .read(purposeRepositoryProvider)
    .answer(transactionId, purpose, alwaysUse: alwaysUse);
