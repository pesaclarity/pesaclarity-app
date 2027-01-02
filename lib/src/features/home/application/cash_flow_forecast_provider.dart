import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/journal_repository.dart';
import '../../../data/repositories/ledger_history.dart';
import '../../../data/repositories/plan_payments_repository.dart';
import '../../../data/repositories/plan_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/forecast/cash_flow_forecast.dart';
import '../../../domain/ledger/bank_balances.dart';
import '../../../domain/time/calendar.dart';
import '../../currency/application/currency_controller.dart';
import '../../income/application/my_plan_providers.dart';
import '../../spaces/application/money_between_spaces_providers.dart';

/// This month's cash-flow forecast for day-to-day accounts (everything but
/// SACCO and money market accounts), or null when there are none or one's
/// balance is unknown (see [isUnanchored]): runway and charges that
/// may not go through are never worked from a balance that is missing.
final cashFlowForecastProvider = FutureProvider<CashFlowForecast?>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final found = await dayToDayOpenings(ref.watch(accountsRepositoryProvider));
  if (found == null) return null;
  final (:accounts, :opened) = found;
  final windowStart = today.addDays(-paceWindowDays).startInstant;
  final tomorrow = today.addDays(1).startInstant;
  final entries = await readLedgerHistory(
    ref,
    from: opened.isBefore(windowStart) ? opened : windowStart,
    to: tomorrow,
  );
  if (accounts.any((a) => isUnanchored(a, entries))) return null;
  // Each account in the base currency; one with no rate leaves the balance
  // a part, and runway is never worked from a part (D-30).
  final converter = ref.watch(currencyConverterProvider);
  final held = (await readJournal(ref)).totalHeldInBaseAt(
    accounts,
    at: tomorrow,
    base: converter.base,
    converter: converter,
  );
  if (held.leftOut.isNotEmpty) return null;
  final plan = await ref
      .watch(planRepositoryProvider)
      .monthPlan(today.yearMonth);

  final marked = await ref
      .watch(planPaymentsRepositoryProvider)
      .markedPaid(plan);
  return CashFlowForecast.project(
    // Worked from the owner's own part (decision 0027, owner's decision 3).
    balanceMinor: held.minor - await notOwnMinorAt(ref, tomorrow),
    today: today,
    plan: plan,
    entries: entries,
    // A bill marked paid is not still to come, and a guess at its payment
    // does not count beside it (DB-20).
    markedPaidMinor: marked.byCategory,
    heldOut: marked.heldOut,
    placements: marked.placements,
    historyFrom: CalendarDate.local(opened),
    // My plan's own daily pace, when set, replaces the learnt one.
    pace: (await ref.watch(myPlanProvider.future)).ownPace,
  );
});
