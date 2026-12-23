import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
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
import '../../balances/application/balances_providers.dart';

export '../../../domain/ledger/ledger_queries.dart';

/// The open space's [LedgerQueries] at the generation the ledger is at:
/// one journal snapshot ([readLedgerSnapshot]) and one read of the whole
/// ledger ([readLedgerHistory]), each shared per generation, so every page
/// that reads a money figure through it reads the same postings (doc 20
/// §7.3). Follows every change to the ledger and every money input with
/// `watch`, never `read`.
final ledgerQueriesProvider = FutureProvider<LedgerQueries>((ref) async {
  ref.watch(ledgerChangesProvider);
  final snapshot = await readLedgerSnapshot(ref);
  final history = await readLedgerHistory(
    ref,
    from: DateTime.utc(1970),
    to: DateTime.utc(9999),
  );
  final accounts = await ref.watch(accountsRepositoryProvider).openings();
  final untracked = await ref.watch(untrackedAccountIdsProvider.future);
  return LedgerQueries(
    snapshot,
    history: history,
    accounts: accounts,
    untracked: untracked,
    converter: ref.watch(currencyConverterProvider),
  );
});

/// A scope of the open space over the Nairobi days [first] to [last].
FinancialScope scopeOf(
  Ref ref,
  CalendarDate first,
  CalendarDate last, {
  AccountScope accounts = AccountScope.all,
  DateTime? asOf,
}) => FinancialScope.days(
  ref.watch(activeSpaceIdProvider),
  first,
  last,
  accounts: accounts,
  asOf: asOf,
);

/// Budget actuals for [month] (doc 20 §7.2): what Plan, the budget alert
/// notifications, Health and month close show for each category, from one
/// journal snapshot, with bills marked paid whose payment no message shows
/// and a guessed duplicate held out while its question is open (DB-20).
/// Reading it matches nothing (DB-17).
final budgetActualsProvider =
    FutureProvider.family<LedgerFigure<MonthReview>, YearMonth>((
      ref,
      month,
    ) async {
      ref.watch(ledgerChangesProvider);
      final plan = await ref.watch(planRepositoryProvider).monthPlan(month);
      final queries = await ref.watch(ledgerQueriesProvider.future);
      final entries = await ref
          .watch(transactionsRepositoryProvider)
          .categoryEntries(from: month.startInstant, to: month.endInstant);
      final markedPaid = await ref
          .watch(planPaymentsRepositoryProvider)
          .markedPaid(plan);
      return queries.budgetActuals(
        FinancialScope.month(ref.watch(activeSpaceIdProvider), month),
        plan,
        entries: entries,
        markedPaid: markedPaid,
      );
    });

/// Today, in the person's time zone.
CalendarDate todayOf(Ref ref) => CalendarDate.local(ref.watch(clockProvider)());
