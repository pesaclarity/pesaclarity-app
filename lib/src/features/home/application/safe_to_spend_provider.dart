import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/plan_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/budget/safe_to_spend.dart';
import '../../../domain/budget/usual_spending_safe.dart';
import '../../../domain/ledger/on_hand.dart';
import '../../../domain/time/calendar.dart';
import '../../balances/application/balances_providers.dart';
import '../../goals/application/goals_aside_providers.dart';
import '../../income/application/income_providers.dart';

/// Today's safe-to-spend, or null until there is a day-to-day budget.
final safeToSpendTodayProvider = FutureProvider<SafeToSpend?>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final month = today.yearMonth;
  // Plan keeps monthly budgets; safe to spend follows the pay cycle when
  // there is a regular payday (as Home's since payday block), with the
  // month's budget prorated to it, and the calendar month otherwise.
  final monthly = await ref
      .watch(planRepositoryProvider)
      .dayToDayBudgetMinor(month);
  if (monthly <= 0) return null;
  final cycle = payCycleOf(
    await ref.watch(paydayProvider.future),
    today: today,
  );
  final first = cycle?.first ?? month.firstDay;
  final budget = cycle == null
      ? monthly
      : prorateMonthlyBudget(monthly, first: cycle.first, last: cycle.last);

  // Four weeks back for the weekend weight, or the whole period if longer.
  final historyStart = today.addDays(-28);
  final from = historyStart.isBefore(first) ? historyStart : first;
  final entries = await ref
      .watch(transactionsRepositoryProvider)
      .categoryEntries(
        from: from.startInstant,
        to: today.addDays(1).startInstant,
      );

  // Unknown On hand is not a budget's worth: no figure (audit SB-2).
  final onHand = await _onHand(ref);
  if (onHand == null) return null;
  // The bills still to pay before the period ends come off first (SB-1);
  // when they cannot be worked out they are unknown, not none.
  final last = cycle?.last ?? month.lastDay;
  final bills = await billsDueBeforeMinor(ref, last.addDays(1));
  if (bills == null) return null;
  final goals = await ref.watch(goalsAsideProvider.future);
  return SafeToSpend.calculate(
    budgetMinor: budget,
    entries: entries,
    today: today,
    weekendWeightPercent: weekendWeightFromHistory(entries, today: today),
    // Below zero once Fuliza is counted: nothing is safe to spend.
    onHandMinor: onHand,
    goalsKeptMinor: goals.totalMinor,
    billsMinor: bills,
    periodFirst: cycle?.first,
    periodLast: cycle?.last,
  );
});

/// Today's Safe to spend from usual spending ([UsualSpendingSafe]), for
/// someone with no day-to-day budget; null otherwise, or without enough
/// history.
final usualSpendingSafeProvider = FutureProvider<UsualSpendingSafe?>((
  ref,
) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final budget = await ref
      .watch(planRepositoryProvider)
      .dayToDayBudgetMinor(today.yearMonth);
  if (budget > 0) return null;
  // Twice the days a usual day needs, so the history's start is seen.
  final entries = await ref
      .watch(transactionsRepositoryProvider)
      .categoryEntries(
        from: today.addDays(-2 * usualSpendingDays).startInstant,
        to: today.addDays(1).startInstant,
      );
  // The bills due before the next money are set aside first, as Until next
  // money sets them aside. Without that figure the bills are unknown, not
  // none: no figure.
  final untilNext = await ref.watch(untilNextMoneyProvider.future);
  if (untilNext == null) return null;
  return UsualSpendingSafe.calculate(
    entries: entries,
    today: today,
    onHandMinor: await _onHand(ref),
    billsMinor: untilNext.billsMinor,
  );
});

/// What Safe to spend starts from: Home's On hand less what the accounts
/// hold for another space ([OnHand.spendableMinor]); null without
/// day-to-day accounts, while one's balance is unknown, or while one is
/// left out for want of a rate (never a part counted as the whole, D-30).
Future<int?> _onHand(Ref ref) async {
  final onHand = await ref.watch(onHandProvider.future);
  if (onHand == null || !onHand.complete) return null;
  return onHand.spendableMinor;
}
