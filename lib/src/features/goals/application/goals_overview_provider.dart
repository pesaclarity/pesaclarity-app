import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/goals_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/debts/payoff_plan.dart';
import '../../../domain/debts/what_you_owe.dart';
import '../../../domain/goals/debt_progress.dart';
import '../../../domain/goals/net_worth.dart';
import '../../../domain/goals/savings_goal.dart';
import '../../../domain/time/calendar.dart';
import '../../debts/application/debt_plan_provider.dart';
import '../../debts/application/owed_reading.dart';
import '../../lending/application/lending_providers.dart';
import 'goals_aside_providers.dart';

/// Everything the Goals tab shows.
class GoalsOverview {
  const GoalsOverview({
    required this.today,
    required this.debts,
    required this.plan,
    required this.goals,
    required this.netWorth,
    required this.lending,
    this.owed = const WhatYouOwe(lines: []),
    this.netWorthLeftOut = const [],
    this.fulizaShown = true,
  });

  final CalendarDate today;
  final DebtProgress debts;

  /// Null when nothing is owed.
  final PayoffComparison? plan;
  final List<SavingsGoal> goals;
  final NetWorth netWorth;

  /// What you owe: the figure Debts and Ask show (NW-4).
  final WhatYouOwe owed;

  /// What [netWorth] leaves out, by name: accounts with no rate or no
  /// anchored balance, and debts in a currency with no rate.
  final List<String> netWorthLeftOut;
  final LendingOverview lending;

  /// Whether the space shows Fuliza (see `FulizaTracking`): until then it
  /// is not named among the examples of debts.
  final bool fulizaShown;
}

final goalsOverviewProvider = FutureProvider<GoalsOverview>((ref) async {
  // Balances set by hand, and every other change, show at once.
  ref.watch(ledgerChangesProvider);
  final now = ref.watch(clockProvider)();
  final today = CalendarDate.local(now);
  final plan = await ref.watch(debtPlanProvider.future);
  final lending = await ref.watch(lendingOverviewProvider.future);

  // Debts, net worth and what is owed from one reading (NW-4).
  final reading = await readOwed(ref, now: now);
  final progress = reading.progress;
  final netWorth = reading.netWorth;
  final journal = reading.queries.journal;
  final names = {
    for (final a in await ref.watch(accountsRepositoryProvider).all())
      a.id: a.name,
  };

  return GoalsOverview(
    today: today,
    debts: progress,
    owed: reading.owed,
    plan: plan,
    goals: await ref.watch(goalsRepositoryProvider).goals(),
    netWorth: netWorth,
    netWorthLeftOut: [
      for (final id in netWorth.leftOutAccountIds) ?names[id],
      for (final c in netWorth.leftOutDebtCurrencies) '$c debts',
    ],
    lending: lending,
    fulizaShown: journal.fulizaShown,
  );
});

/// Reloads Goals, Lent and borrowed, and Debts after a change, and what
/// the goals kept aside take off On hand.
void refreshGoals(ProviderContainer container) {
  container
    ..invalidate(goalsAsideProvider)
    ..invalidate(debtPlanProvider)
    ..invalidate(lendingOverviewProvider)
    ..invalidate(goalsOverviewProvider);
}
