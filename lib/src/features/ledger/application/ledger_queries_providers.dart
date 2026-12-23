import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/provider_reader.dart';
import '../../../data/currency/currency_service.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/journal_repository.dart';
import '../../../data/repositories/ledger_history.dart';
import '../../../data/repositories/plan_payments_repository.dart';
import '../../../data/repositories/plan_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/ledger/ledger_queries.dart';
import '../../../domain/plan/month_plan.dart';
import '../../../domain/time/calendar.dart';

export '../../../domain/ledger/ledger_queries.dart';

/// The open space's [LedgerQueries] at the generation the ledger is at:
/// one journal snapshot ([readLedgerSnapshot]) and one read of the whole
/// ledger ([ledgerHistoryAtGenerationProvider]), each shared per
/// generation, so every figure read through it at that generation comes
/// from the same postings (doc 20 §7.3). Like [readJournal], it follows no
/// provider that changes, so a provider that is only read, not listened
/// to, still gets its value; callers watch `ledgerChangesProvider`
/// themselves. [untracked] are the accounts no longer tracked, for figures
/// that leave them out.
Future<LedgerQueries> readLedgerQueries(
  Ref ref, {
  Set<int> untracked = const {},
}) => _queries(ref.watch, untracked);

/// As [readLedgerQueries], for a job that runs outside any provider's build:
/// it reads the same snapshot and follows nothing.
Future<LedgerQueries> readLedgerQueriesNow(
  ProviderReader read, {
  Set<int> untracked = const {},
}) => _queries(read, untracked);

Future<LedgerQueries> _queries(ProviderReader get, Set<int> untracked) async {
  // The currency settings settle first, so the converter the snapshot and
  // the ledger are read with is the one the whole read uses: a provider
  // read and not listened to is not rebuilt when a dependency changes
  // while it loads, and would wait for good.
  try {
    await get(currencyServiceProvider.future);
  } on Object {
    // No settings read: the converter has no rates, as before.
  }
  final snapshot = await readLedgerSnapshotWith(get);
  final journal = get(journalRepositoryProvider);
  final transactions = get(transactionsRepositoryProvider);
  final history = await get(
    ledgerHistoryAtGenerationProvider((journal.generation, transactions))
        .future,
  );
  return LedgerQueries(
    snapshot,
    history: history,
    accounts: await get(accountsRepositoryProvider).openings(),
    untracked: untracked,
    converter: get(currencyConverterProvider),
  );
}

/// [readLedgerQueries] for widgets, which listen: follows every change to
/// the ledger.
final ledgerQueriesProvider = FutureProvider<LedgerQueries>((ref) {
  ref.watch(ledgerChangesProvider);
  return readLedgerQueries(ref);
});

/// Budget actuals for [month] (doc 20 §7.2): what Plan, the budget alert
/// notifications, bill reminders and Health show for each category, from
/// one journal snapshot, with bills marked paid whose payment no message
/// shows and a guessed duplicate held out while its question is open
/// (DB-20). Reading it matches nothing (DB-17). Callers watch
/// `ledgerChangesProvider` themselves, as with [readLedgerQueries].
Future<LedgerFigure<MonthReview>> readBudgetActuals(Ref ref, YearMonth month) =>
    _budgetActuals(ref.watch, month);

/// As [readBudgetActuals], outside any provider's build.
Future<LedgerFigure<MonthReview>> readBudgetActualsNow(
  ProviderReader read,
  YearMonth month,
) => _budgetActuals(read, month);

Future<LedgerFigure<MonthReview>> _budgetActuals(
  ProviderReader get,
  YearMonth month,
) async {
  final plan = await get(planRepositoryProvider).monthPlan(month);
  final queries = await _queries(get, const {});
  final entries = await get(transactionsRepositoryProvider)
      .categoryEntries(from: month.startInstant, to: month.endInstant);
  final markedPaid = await get(planPaymentsRepositoryProvider).markedPaid(plan);
  return queries.budgetActuals(
    FinancialScope.month(get(activeSpaceIdProvider), month),
    plan,
    entries: entries,
    markedPaid: markedPaid,
  );
}
