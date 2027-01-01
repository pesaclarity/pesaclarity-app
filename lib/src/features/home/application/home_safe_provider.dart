import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/provider_reader.dart';
import '../../../core/time/clock.dart';
import '../../../data/repositories/daily_amounts_repository.dart';
import '../../../data/repositories/plan_repository.dart';
import '../../../domain/budget/safe_to_spend.dart';
import '../../../domain/budget/until_next_money.dart';
import '../../../domain/budget/usual_spending_safe.dart';
import '../../../domain/income/income_sources.dart';
import '../../../domain/time/calendar.dart';
import '../../balances/application/balances_providers.dart';
import '../../income/application/income_providers.dart';
import 'cash_flow_forecast_provider.dart';
import 'safe_to_spend_provider.dart';

/// Which safe to spend Home shows: the month's plan for a salary alone
/// ([monthly]); with no day-to-day budget, what a usual day costs
/// ([usual]); otherwise what is on hand spread until the next money
/// ([untilNext]), which On hand and Make it last also read. All null until
/// there is one.
class HomeSafe {
  const HomeSafe({this.monthly, this.usual, this.untilNext});

  final SafeToSpend? monthly;
  final UsualSpendingSafe? usual;
  final UntilNextMoney? untilNext;

  /// Today's money is spent, the plan is used up or a payment may not go
  /// through: the support card never asks then.
  bool tight({bool failingCharges = false}) =>
      (monthly != null &&
          (monthly!.isBudgetUsedUp || monthly!.leftTodayMinor <= 0)) ||
      (usual != null && (usual!.belowZero || usual!.leftTodayMinor <= 0)) ||
      (usual == null &&
          untilNext != null &&
          !untilNext!.noFigure &&
          (untilNext!.runsOutEarly || untilNext!.leftTodayMinor <= 0)) ||
      failingCharges;
}

/// The monthly figure Home shows from [monthlySafe]: a salary alone keeps
/// it; everyone else plans until the next money (null).
SafeToSpend? homeMonthly(SafeToSpend? monthlySafe, IncomeSources sources) =>
    monthlySafe != null &&
        monthlyPlanFits(sources, hasBudget: monthlySafe.budgetMinor > 0)
    ? monthlySafe
    : null;

final homeSafeProvider = Provider<HomeSafe>((ref) {
  // A figure that fails leaves the card without one, never silently: the
  // failure is reported so it can be put right.
  void reportIfFailed(AsyncValue<Object?> value, String doing) {
    if (value case AsyncError(:final error, :final stackTrace)) {
      reportReadFailure(error, stackTrace, doing);
    }
  }

  final monthlyRead = ref.watch(safeToSpendTodayProvider);
  reportIfFailed(monthlyRead, "working out this month's Safe to spend");
  final monthly = homeMonthly(
    monthlyRead.value,
    ref.watch(incomeSourcesProvider).value ?? const IncomeSources({}),
  );
  if (monthly != null) return HomeSafe(monthly: monthly);
  final usual = ref.watch(usualSpendingSafeProvider);
  reportIfFailed(usual, 'working out Safe to spend from usual spending');
  final untilNext = ref.watch(untilNextMoneyProvider);
  reportIfFailed(untilNext, 'working out Safe to spend until the next money');
  return HomeSafe(usual: usual.value, untilNext: untilNext.value);
});

/// Today's Safe to spend as Home's card shows it, for readers outside Home
/// (the daily notification, Ask): the same figure in the same order, the
/// monthly plan for a salary alone, else usual spending, else until the
/// next money (audit SB-4). Null when Home shows no figure.
final homeSafeTodayProvider =
    FutureProvider<({int leftTodayMinor, int overTodayMinor})?>((ref) async {
      final monthly = homeMonthly(
        await ref.watch(safeToSpendTodayProvider.future),
        await ref.watch(incomeSourcesProvider.future),
      );
      if (monthly != null) {
        return (
          leftTodayMinor: monthly.leftTodayMinor,
          overTodayMinor: monthly.overTodayMinor,
        );
      }
      final usual = await ref.watch(usualSpendingSafeProvider.future);
      if (usual != null) {
        final over = usual.spentTodayMinor - usual.dayMinor;
        return (
          leftTodayMinor: usual.leftTodayMinor,
          overTodayMinor: over < 0 ? 0 : over,
        );
      }
      final untilNext = await ref.watch(untilNextMoneyProvider.future);
      if (untilNext == null || untilNext.noFigure) return null;
      return (
        leftTodayMinor: untilNext.leftTodayMinor,
        overTodayMinor: untilNext.overTodayMinor,
      );
    });

/// Whether money is tight today (see [HomeSafe.tight]).
final homeMoneyTightProvider = Provider<bool>((ref) {
  final forecast = ref.watch(cashFlowForecastProvider).value;
  return ref
      .watch(homeSafeProvider)
      .tight(failingCharges: forecast?.failingCharges.isNotEmpty ?? false);
});

/// The daily amount of someone on Home's monthly figure: the period's
/// day-to-day money left at the start of today ([monthlyDailyMinor]),
/// spread over the days left in it, today included. Null when Home plans to the next money.
/// Reading it writes nothing: [keepTodaysDailyAmount] keeps it (DB-17).
final monthlyDailyAmountProvider = FutureProvider<int?>((ref) async {
  final monthly = ref.watch(homeSafeProvider).monthly;
  if (monthly == null) return null;
  return monthlyDailyMinor(
    monthly,
    CalendarDate.local(ref.watch(clockProvider)()),
  );
});

/// Keeps today's daily amount, the one Home shows: the monthly figure's
/// for someone on it ([monthlyDailyMinor]), else what is on hand spread
/// until the next money ([untilNextMoneyProvider]), unless the balance is
/// not known or an account is left out for want of a rate. The last value of the day wins, so days within the daily
/// amount, freezes, reminders and the look-back judge each day by its own
/// amount. Writes only when it changed.
///
/// A job (`LedgerJobs`): it runs when the app opens Personal, after
/// messages are read and after each change to the ledger, never while
/// Home reads (DB-17).
Future<void> keepTodaysDailyAmount(ProviderReader read) async {
  final today = CalendarDate.local(read(clockProvider)());
  final sources = await read(incomeSourcesProvider.future);
  final monthly = homeMonthly(
    await read(safeToSpendTodayProvider.future),
    sources,
  );
  int? daily;
  final usual = monthly == null
      ? await read(usualSpendingSafeProvider.future)
      : null;
  if (monthly != null) {
    daily = monthlyDailyMinor(monthly, today);
  } else if (usual != null) {
    // The amount Home shows before today's spending.
    daily = usual.dayMinor;
  } else {
    final untilNext = await read(untilNextMoneyProvider.future);
    final budget = await read(planRepositoryProvider)
        .dayToDayBudgetMinor(today.yearMonth);
    if (untilNext != null &&
        !untilNext.noFigure &&
        !monthlyPlanFits(sources, hasBudget: budget > 0)) {
      daily = untilNext.dailyMinor;
    }
  }
  if (daily == null) return;
  await read(dailyAmountsRepositoryProvider).record(today, daily);
}

/// [safe]'s money left at the start of [today] (the budget left, held to
/// On hand less the bills when that is less) over the days left in its
/// period, today included; never below zero.
int monthlyDailyMinor(SafeToSpend safe, CalendarDate today) {
  // The period's own days (a pay cycle's, not the calendar month's), and
  // no more than On hand less the bills allows (audit SB-3).
  final daysLeft = safe.weekdaysLeft + safe.weekendDaysLeft;
  var left = safe.budgetMinor - safe.spentBeforeTodayMinor;
  final cap = safe.capMinor;
  if (cap != null && cap < left) left = cap;
  return left <= 0 || daysLeft <= 0 ? 0 : left ~/ daysLeft;
}
