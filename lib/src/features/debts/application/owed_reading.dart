import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/borrowing_items.dart';
import '../../../data/repositories/debts_repository.dart';
import '../../../domain/debts/debt.dart';
import '../../../domain/debts/what_you_owe.dart';
import '../../../domain/enums.dart';
import '../../../domain/goals/debt_progress.dart';
import '../../../domain/goals/net_worth.dart';
import '../../../domain/time/calendar.dart';
import '../../balances/application/balances_providers.dart';
import '../../ledger/application/ledger_queries_providers.dart';
import '../../lending/application/lending_providers.dart';

/// Debts, net worth and "What you owe" read once, from the same registers
/// and the same ledger snapshot, so Goals, Debts and Ask cannot disagree
/// (Phase 1, NW-4).
class OwedReading {
  const OwedReading({
    required this.debts,
    required this.progress,
    required this.netWorth,
    required this.owed,
    required this.queries,
    required this.notBorrowed,
  });

  /// Every debt in Debts, cleared ones too.
  final List<Debt> debts;
  final DebtProgress progress;
  final NetWorth netWorth;
  final WhatYouOwe owed;
  final LedgerQueries queries;

  /// Transactions answered "Not borrowed".
  final Set<int> notBorrowed;
}

/// Reads [OwedReading] at [now] inside a provider's build.
Future<OwedReading> readOwed(Ref ref, {required DateTime now}) async {
  final month = CalendarDate.local(now).yearMonth;
  final debtsRepository = ref.watch(debtsRepositoryProvider);
  final debts = await debtsRepository.debts(today: CalendarDate.local(now));
  final progress = DebtProgress.of(
    debts,
    await debtsRepository.startingBalances(),
  );
  final lending = await ref.watch(lendingOverviewProvider.future);
  final untracked = await ref.watch(untrackedAccountIdsProvider.future);
  final queries = await readLedgerQueries(ref, untracked: untracked);
  // A debt linked to an account counts through it (NW-2, NW-3): the
  // registers leave it out.
  final linked = {
    for (final d in debts)
      if (d.accountId != null) d.id,
  };
  final repaid = await debtsRepository.repaidBetweenByCurrency(
    month.startInstant,
    now,
    excluding: linked,
  );
  final owedElsewhere = <String, int>{};
  var owedInBase = 0;
  for (final d in debts) {
    if (d.accountId != null || d.balanceMinor <= 0) continue;
    if (d.currency == BaseCurrency.code) {
      owedInBase += d.balanceMinor;
    } else {
      owedElsewhere[d.currency] =
          (owedElsewhere[d.currency] ?? 0) + d.balanceMinor;
    }
  }
  final notBorrowed = await notBorrowedIds(ref.watch(appDatabaseProvider));
  final base = BaseCurrency.code;
  final scope = FinancialScope(
    spaceId: ref.watch(activeSpaceIdProvider),
    from: month.startInstant,
    to: now,
    asOf: now,
  );
  final registers = LoanRegisters(
    debtsOwedMinor: owedInBase,
    debtsOwedElsewhere: owedElsewhere,
    overdraftAccountIds: {
      for (final d in debts)
        if (d.type == DebtType.overdraft) ?d.accountId,
    },
    debtsRepaidThisMonthMinor: repaid[base] ?? 0,
    debtsRepaidThisMonthElsewhere: {
      for (final MapEntry(:key, :value) in repaid.entries)
        if (key != base) key: value,
    },
    lentOutstandingMinor: lending.owedToYouMinor,
    lentOutstandingAtMonthStartMinor: lending.lent.fold(
      0,
      (sum, l) => sum + l.outstandingAt(month.firstDay),
    ),
    notBorrowed: notBorrowed,
  );
  final names = {
    for (final a in await ref.watch(accountsRepositoryProvider).all())
      a.id: a.name,
  };
  return OwedReading(
    debts: debts,
    progress: progress,
    netWorth: queries.netWorth(scope, registers: registers).value,
    owed: queries
        .whatYouOwe(
          scope,
          registers: registers,
          names: names,
          debts: [
            for (final d in debts)
              (
                id: d.id,
                lender: d.lender,
                type: d.type,
                balanceMinor: d.balanceMinor,
                currency: d.currency,
                accountId: d.accountId,
              ),
          ],
        )
        .value,
    queries: queries,
    notBorrowed: notBorrowed,
  );
}
