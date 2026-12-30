import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/provider_reader.dart';
import '../../../core/time/clock.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/debts_repository.dart';
import '../../../domain/debts/debt.dart';
import '../../../domain/debts/debt_accounts.dart';
import '../../../domain/time/calendar.dart';
import '../../balances/application/balances_providers.dart';
import '../../goals/application/goals_overview_provider.dart';
import '../../ledger/application/ledger_queries_providers.dart';
import 'debts_overview_provider.dart';

/// Where the debts the person said are on no listed account are kept, by
/// id: they count as debts of their own and are not asked about again.
const debtAccountNotListedKey = 'debts.accountNotListed';

/// The Fuliza and overdraft debts not linked to an account, with the
/// accounts each could be on (Phase 1, NW-2, NW-3; [debtAccountCandidates]).
Map<int, List<int>> debtAccountChoices(
  LedgerQueries queries,
  Iterable<Debt> debts, {
  required DateTime at,
  Set<int> notListed = const {},
}) {
  final tracked = [
    for (final a in queries.accounts)
      if (!queries.untracked.contains(a.id)) a,
  ];
  return {
    for (final d in debts)
      if (d.accountId == null &&
          d.balanceMinor > 0 &&
          isOwedOnAnAccount(d.type) &&
          !notListed.contains(d.id))
        d.id: debtAccountCandidates(
          type: d.type,
          currency: d.currency,
          accounts: tracked,
          fulizaOwed: (a) => queries.journal.fulizaOwedCountedAt(a, at: at),
          worth: (a) => queries.journal.worthAt(a, at: at),
        ),
  };
}

/// The debts the person said are on no listed account.
Future<Set<int>> debtsOnNoListedAccount(AppSettingsRepository settings) async {
  final ids = (await settings.readJson(debtAccountNotListedKey))?['ids'];
  return {
    if (ids is List)
      for (final id in ids)
        if (id is int) id,
  };
}

/// The ledger job: links each Fuliza or overdraft debt to the one account
/// it can be on, when there is exactly one (owner, 29 Dec 2026). With
/// several, Debts asks which; with none, it counts as a debt of its own.
/// Never chosen by amount. Idempotent: a linked debt is left as it is.
Future<void> linkDebtAccounts(ProviderReader read) async {
  final now = read(clockProvider)();
  final repository = read(debtsRepositoryProvider);
  final debts = await repository.debts(today: CalendarDate.local(now));
  if (!debts.any((d) => d.accountId == null && isOwedOnAnAccount(d.type))) {
    return;
  }
  final queries = await readLedgerQueriesNow(
    read,
    untracked: await read(untrackedAccountIdsProvider.future),
  );
  final choices = debtAccountChoices(
    queries,
    debts,
    at: now,
    notListed: await debtsOnNoListedAccount(
      read(appSettingsRepositoryProvider),
    ),
  );
  for (final MapEntry(key: debtId, value: accounts) in choices.entries) {
    if (accounts.length == 1) {
      await repository.setAccount(debtId, accounts.single);
    }
  }
}

void _refresh(ProviderContainer container) {
  container
    ..invalidate(debtsOverviewProvider)
    ..invalidate(goalsOverviewProvider);
}

/// "Which account is this on?": [accountId].
Future<void> debtIsOnAccount(
  ProviderContainer container,
  int debtId,
  int accountId,
) async {
  await container.read(debtsRepositoryProvider).setAccount(debtId, accountId);
  _refresh(container);
}

/// "Another account": it counts as a debt of its own, and is not asked
/// about again.
Future<void> debtOnNoListedAccount(
  ProviderContainer container,
  int debtId,
) async {
  final settings = container.read(appSettingsRepositoryProvider);
  final ids = await debtsOnNoListedAccount(settings);
  await settings.writeJson(debtAccountNotListedKey, {
    'ids': [...ids, debtId],
  });
  _refresh(container);
}
