import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/debts_repository.dart';
import '../../../data/repositories/journal_repository.dart';
import '../../../data/repositories/ledger_controls_repository.dart';
import '../../../domain/debts/debt.dart';
import '../../../domain/debts/loan_reconciliation.dart';
import '../../../domain/ledger/balance_check.dart';
import '../../../domain/ledger/period_close.dart';
import '../../../domain/time/calendar.dart';

/// What was kept for one gap (mockup 03 B): (status, reason), or null.
final gapExceptionProvider = FutureProvider.autoDispose
    .family<({bool ignored, String reason})?, BalanceGap>((ref, gap) async {
      final kept = await ref
          .watch(ledgerControlsRepositoryProvider)
          .exceptionFor(gap);
      return kept == null
          ? null
          : (ignored: kept.status == 'written_off', reason: kept.reason ?? '');
    });

/// Every loan, for the loan check (mockup 03 C).
final loansToCheckProvider = FutureProvider.autoDispose<List<Debt>>((ref) {
  final today = CalendarDate.local(ref.watch(clockProvider)());
  return ref.watch(debtsRepositoryProvider).debts(today: today);
});

/// The months closed (doc 15 §A.2.2).
final closedPeriodsProvider = FutureProvider.autoDispose<ClosedPeriods>(
  (ref) => ref.watch(ledgerControlsRepositoryProvider).closed(),
);

/// Keeps "still waiting" or "ignore" for [gap], with [reason].
Future<void> keepGapChoice(
  WidgetRef ref,
  BalanceGap gap,
  String currency,
  ExceptionChoice choice,
  String reason,
) async {
  await ref
      .read(ledgerControlsRepositoryProvider)
      .keepException(
        gap,
        currency: currency,
        choice: choice,
        reason: reason,
        at: ref.read(clockProvider)(),
      );
  ref.invalidate(gapExceptionProvider(gap));
}

/// The loan against the lender's balance on [day].
Future<LoanReconciliation> checkLoan(
  WidgetRef ref,
  int debtId,
  int lenderMinor,
  CalendarDate day,
) => ref
    .read(driftDebtsRepositoryProvider)
    .loanCheck(debtId, lenderBalanceMinor: lenderMinor, statementDate: day);

/// Saves the one dated interest adjustment [check] allows.
Future<void> saveInterestAdjustment(
  WidgetRef ref,
  int debtId,
  LoanReconciliation check,
  String reason,
) async {
  await ref
      .read(driftDebtsRepositoryProvider)
      .addInterestAdjustment(
        debtId,
        check,
        reason: reason,
        at: ref.read(clockProvider)(),
      );
  ref.invalidate(loansToCheckProvider);
}

/// Closes [m], keeping the journal's balances at its end as its snapshot:
/// posted up to date first, so what was written just before (an invoice
/// issued, a payment typed in) is in it (DB-13).
Future<void> closeMonth(WidgetRef ref, YearMonth m) async {
  final AppDatabase db = ref.read(appDatabaseProvider);
  final journal = JournalRepository(db);
  await journal.sync();
  final balances = await journal.balances(at: m.next.startInstant);
  await ref
      .read(ledgerControlsRepositoryProvider)
      .closePeriod(
        ClosedPeriods.keyOf(m),
        totals: {
          for (final MapEntry(key: (a, c), :value) in balances.entries)
            '${a.key}/$c': value,
        },
        at: ref.read(clockProvider)(),
      );
  ref.invalidate(closedPeriodsProvider);
}
