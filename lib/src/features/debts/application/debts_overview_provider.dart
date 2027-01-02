import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/debts_repository.dart';
import '../../../data/repositories/fuliza_tracking.dart';
import '../../../data/repositories/journal_repository.dart';
import '../../../data/repositories/sacco_links.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/debts/debt.dart';
import '../../../domain/debts/fuliza_tracker.dart';
import '../../../domain/debts/payoff_order.dart';
import '../../../domain/debts/payoff_plan.dart';
import '../../../domain/debts/what_you_owe.dart';
import '../../../domain/ledger/balances.dart';
import '../../../domain/ledger/fuliza_debt.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/time/calendar.dart';
import 'debt_accounts.dart';
import 'owed_reading.dart';

/// Where the chosen payoff strategy is kept.
const debtStrategySettingKey = 'debts.strategy';

/// The payoff strategy the person chose, and their own order for custom.
class DebtPreference {
  const DebtPreference({required this.strategy, required this.customOrder});

  final PayoffStrategy strategy;
  final List<int> customOrder;

  PayoffOptions options(YearMonth startMonth, {int extraMonthlyMinor = 0}) =>
      PayoffOptions(
        startMonth: startMonth,
        strategy: strategy,
        customOrder: customOrder,
        extraMonthlyMinor: extraMonthlyMinor,
      );
}

/// The chosen strategy. Before any choice, a saved custom order means custom
/// and otherwise avalanche, as before the choice existed.
final debtPreferenceProvider = FutureProvider<DebtPreference>((ref) async {
  final order = await ref.watch(debtsRepositoryProvider).customOrder();
  final saved = await ref
      .watch(appSettingsRepositoryProvider)
      .readJson(debtStrategySettingKey);
  final name = saved?['strategy'];
  final strategy = PayoffStrategy.values
      .where((s) => s.name == name)
      .firstOrNull;
  return DebtPreference(
    strategy:
        strategy ??
        (order.isEmpty ? PayoffStrategy.avalanche : PayoffStrategy.custom),
    customOrder: order,
  );
});

/// Saves [strategy]. Choosing custom without an order of their own keeps the
/// order the debts are in now.
Future<void> saveDebtStrategy(
  ProviderContainer container,
  PayoffStrategy strategy, {
  List<int> currentOrder = const [],
}) async {
  final debts = container.read(debtsRepositoryProvider);
  if (strategy == PayoffStrategy.custom &&
      (await debts.customOrder()).isEmpty &&
      currentOrder.isNotEmpty) {
    await debts.setCustomOrder(currentOrder);
  }
  await container.read(appSettingsRepositoryProvider).writeJson(
    debtStrategySettingKey,
    {'strategy': strategy.name},
  );
}

/// Everything the Debts screen shows.
class DebtsOverview {
  const DebtsOverview({
    required this.today,
    required this.debts,
    required this.startingBalances,
    required this.preference,
    required this.plan,
    required this.fuliza,
    this.fulizaShown = true,
    this.fulizaLines = const [],
    this.checkOffDays = const {},
    this.borrowing = const [],
    this.owed = const WhatYouOwe(lines: []),
    this.accountQuestions = const [],
  });

  /// Fuliza and overdraft debts that could be on more than one account:
  /// "Which account is this on?" (NW-2, NW-3), with each account's name.
  final List<({Debt debt, List<({int id, String name})> accounts})>
  accountQuestions;

  /// What you owe: every debt, Fuliza on each line and borrowed money no
  /// debt holds, in the base currency; the figure Goals and Ask show too
  /// (NW-4).
  final WhatYouOwe owed;

  /// Money borrowed that no debt holds, oldest first, with what of each is
  /// still owed: "Is this one of your debts?" (NW-1).
  final List<({LedgerEntry entry, int leftMinor})> borrowing;

  /// SACCO loans taken off by check-off from salary: the payday each is
  /// taken on, by debt id.
  final Map<int, int> checkOffDays;

  final CalendarDate today;

  /// Debts still owed, in payoff order.
  final List<Debt> debts;

  /// What was first owed on each debt, by id.
  final Map<int, int> startingBalances;

  final DebtPreference preference;

  /// The plan with today's strategy and no extra.
  final PayoffPlan plan;

  /// This month's Fuliza use; null when there was none, or while the space
  /// does not show Fuliza.
  final FulizaTrackerMonth? fuliza;

  /// Whether the space shows Fuliza (see `FulizaTracking`): until then
  /// Fuliza is not named, not even as an example.
  final bool fulizaShown;

  /// Fuliza owed now on each M-Pesa line that owes it, in account order
  /// (Phase 1, FZ-3): each line's debt is its own.
  final List<FulizaLine> fulizaLines;

  /// Fuliza owed on the first line owing it; null when none does.
  FulizaDebt? get fulizaDebt => fulizaLines.firstOrNull?.debt;

  /// How much of [debt] is paid off, from 0 to 1.
  double paidFraction(Debt debt) {
    final start = startingBalances[debt.id] ?? 0;
    if (start <= 0 || debt.balanceMinor >= start) return 0;
    return 1 - debt.balanceMinor / start;
  }
}

final debtsOverviewProvider = FutureProvider<DebtsOverview>((ref) async {
  // Fuliza and repayments are read from the ledger: follow its changes.
  ref.watch(ledgerChangesProvider);
  final now = ref.watch(clockProvider)();
  final today = CalendarDate.local(now);
  final repository = ref.watch(debtsRepositoryProvider);
  final db = ref.watch(appDatabaseProvider);
  final checkOffs = await checkOffDaysByDebt(db);
  final reading = await readOwed(ref, now: now);
  final names = {
    for (final a in await ref.watch(accountsRepositoryProvider).all())
      a.id: a.name,
  };
  final preference = await ref.watch(debtPreferenceProvider.future);
  final owed = [
    for (final d in await repository.debts(today: today))
      if (d.balanceMinor > 0) d,
  ];
  final ordered = payoffOrder(
    owed,
    preference.strategy,
    customOrder: preference.customOrder,
  );

  final month = today.yearMonth;
  final entries = await ref
      .watch(transactionsRepositoryProvider)
      .ledgerEntries(
        from: month.previous.startInstant,
        to: today.addDays(1).startInstant,
      );
  final fuliza = FulizaTracker.of(entries, asOf: today).month(month);

  // Fuliza owed needs the whole M-Pesa history, back to the last message
  // that printed the total.
  final fulizaLines = <FulizaLine>[];
  final journal = await readJournal(ref);
  for (final account
      in await ref.watch(accountsRepositoryProvider).openings()) {
    if (!account.canOweFuliza) continue;
    final at = today.addDays(1).startInstant;
    // What is owed comes from the journal; when it is due and its daily
    // charges from Fuliza's messages. Active Fuliza (a draw or repayment
    // in the last three months of records) is a real debt, listed whether
    // or not "Track Fuliza" is on, as net worth counts it; with none,
    // nothing is listed (owner, 22 Dec 2026).
    final owed = journal.fulizaOwedCountedAt(account, at: at);
    if (owed <= 0) continue;
    final history = await ref
        .watch(transactionsRepositoryProvider)
        .ledgerEntries(from: account.openingDate, to: at);
    final last = await lastFulizaAt(db, accountId: account.id);
    fulizaLines.add(
      FulizaLine(
        account: account,
        name: names[account.id] ?? 'M-Pesa',
        debt: WalletWalk.of(account, history).fuliza.withOwed(owed),
        walletMinor: journal.walletAt(account, at: at),
        lastMessage: last == null ? null : CalendarDate.local(last),
      ),
    );
  }

  return DebtsOverview(
    today: today,
    debts: ordered,
    startingBalances: await repository.startingBalances(),
    preference: preference,
    plan: PayoffPlan.simulate(ordered, preference.options(month)),
    fuliza: !journal.fulizaShown || fuliza.usage.drawCount == 0 ? null : fuliza,
    fulizaShown: journal.fulizaShown,
    fulizaLines: fulizaLines,
    checkOffDays: checkOffs,
    owed: reading.owed,
    accountQuestions: [
      for (final MapEntry(key: id, value: accounts) in debtAccountChoices(
        reading.queries,
        reading.debts,
        at: now,
        notListed: await debtsOnNoListedAccount(
          ref.watch(appSettingsRepositoryProvider),
        ),
      ).entries)
        if (accounts.length > 1)
          (
            debt: reading.debts.firstWhere((d) => d.id == id),
            accounts: [
              for (final a in accounts) (id: a, name: names[a] ?? 'Account'),
            ],
          ),
    ],
    borrowing: reading.queries.borrowingQuestions(
      asOf: now,
      notBorrowed: reading.notBorrowed,
    ),
  );
});

/// Fuliza owed on one M-Pesa line (Phase 1, FZ-3).
class FulizaLine {
  const FulizaLine({
    required this.account,
    required this.name,
    required this.debt,
    required this.walletMinor,
    required this.lastMessage,
  });

  final AccountOpening account;

  /// The line's account name.
  final String name;

  /// What is owed, due and charged on this line.
  final FulizaDebt debt;

  /// What the line's wallet holds, for "Fuliza is paid".
  final int walletMinor;

  /// The day of the line's latest Fuliza message, or null with none.
  final CalendarDate? lastMessage;
}

/// What you owe, the figure Debts and Goals show, for the Health card in
/// Insights (Phase 2, L-5): shown beside the score, never scored.
final whatYouOweProvider = FutureProvider<WhatYouOwe>(
  (ref) async => (await ref.watch(debtsOverviewProvider.future)).owed,
);
