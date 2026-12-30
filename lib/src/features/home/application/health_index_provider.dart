import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/leakage_repository.dart';
import '../../../data/repositories/ledger_history.dart';
import '../../../data/repositories/plan_payments_repository.dart';
import '../../../data/repositories/plan_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/health/health_index.dart';
import '../../../domain/health/health_inputs.dart';
import '../../../domain/plan/month_plan.dart';
import '../../../domain/time/calendar.dart';
import '../../balances/application/balances_providers.dart';
import '../../ledger/application/ledger_queries_providers.dart';

/// The index for the last full month, and its change on the month before.
class HealthOnHome {
  const HealthOnHome(this.index, this.change);

  final HealthIndex index;

  /// Null when the month before has no transactions to score.
  final int? change;
}

/// The Financial Health Index for the last full Nairobi month, or null when
/// that month has no transactions.
final healthIndexProvider = FutureProvider<HealthOnHome?>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final month = today.yearMonth.previous;
  final before = month.previous;
  // Read first: the figures below come from this one journal snapshot.
  final queries = await readLedgerQueries(ref);

  // A line no longer tracked is not savings: it leaves every total.
  final untracked = await ref.watch(untrackedAccountIdsProvider.future);
  final accounts = [
    for (final a in await ref.watch(accountsRepositoryProvider).openings())
      if (!untracked.contains(a.id)) a,
  ];
  final plans = ref.watch(planRepositoryProvider);
  final payments = ref.watch(planPaymentsRepositoryProvider);
  final monthPlan = await plans.monthPlan(month);
  final beforePlan = await plans.monthPlan(before);

  // A month's slack before the first scored month lets Fuliza repayments
  // find their draws; balances need everything since each account opened.
  var from = before.previous.startInstant;
  for (final a in accounts) {
    if (a.openingDate.isBefore(from)) from = a.openingDate;
  }
  final entries = await readLedgerHistory(
    ref,
    from: from,
    to: month.endInstant,
  );

  final journal = queries.journal;
  final spaceId = ref.watch(activeSpaceIdProvider);
  // Confirmed leakage only counts (D-L).
  final assessments = await ref.watch(leakageRepositoryProvider).all();
  Future<HealthIndex?> scoreOf(MonthPlan plan) async {
    if (!entries.any((e) => plan.month.contains(e.date))) return null;
    final markedPaid = await payments.markedPaid(plan);
    final actuals = await readBudgetActuals(ref, plan.month);
    return HealthIndex.compute(
      HealthInputs.forMonth(
        plan: plan,
        history: entries,
        savingsBalanceMinor: journal.totalWalletAt(
          accounts,
          at: plan.month.endInstant,
          where: (a) => a.isSavings,
        ),
        journal: journal,
        leakageAssessments: assessments,
        markedPaid: markedPaid.bills,
        heldOut: markedPaid.heldOut,
        placed: markedPaid.placed,
        // The month's figures as Home, Insights and Plan read them, from
        // the query layer: split payments by their parts (DB-22), the
        // journal's adjustment entries counted once (DB-16).
        totals: queries.totals(FinancialScope.month(spaceId, plan.month)).value,
        review: actuals.value,
      ),
    );
  }

  final current = await scoreOf(monthPlan);
  if (current == null) return null;
  return HealthOnHome(current, current.changeSince(await scoreOf(beforePlan)));
});
