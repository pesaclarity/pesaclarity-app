// Lineage L1 (personal): the "Track Fuliza" switch is a display setting but
// changes calculated liabilities and net positions on every page that reads
// the journal through `readJournal` (journal_repository.dart:1441-1453,
// `withFuliza(shown: ...)`, journal_balances.dart:207-214). D12 reported net
// worth and On hand; this checks every personal page that reads it.
//
// Correct behaviour (invariant I12): a presentation switch never changes an
// accounting result. Hiding Fuliza may hide rows, never the 1,010 owed.
//
// Synthetic: M-Pesa from 1 Dec 2026; 2,000 in, a 3,000 payment funded by a
// 1,000 Fuliza draw (+10 access fee). On 20 Dec 1,010 is owed, wallet 0.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/fuliza_tracking.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/features/accounts/application/mpesa_family_providers.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/debts/application/debts_overview_provider.dart';
import 'package:pesaclarity/src/features/goals/application/goals_overview_provider.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 20, 7);

Future<void> _seed(AppDatabase db) async {
  final mpesa = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: DateTime.utc(2026, 12),
          openingBalanceMinor: const Value(0),
        ),
      );
  Future<void> add(
    DateTime at,
    int shillings, {
    TransactionDirection direction = TransactionDirection.outflow,
    TransactionKind kind = TransactionKind.till,
    int fee = 0,
    int? balance,
    int? owed,
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: at,
          amountMinor: kes(shillings),
          direction: direction,
          kind: Value(kind),
          feeMinor: Value(kes(fee)),
          balanceAfterMinor: Value(balance == null ? null : kes(balance)),
          owedAfterMinor: Value(owed == null ? null : kes(owed)),
          source: TransactionSource.sms,
        ),
      );
  await add(
    eat(2026, 12, 5, 9),
    2000,
    direction: TransactionDirection.inflow,
    kind: TransactionKind.received,
    balance: 2000,
  );
  await add(eat(2026, 12, 10, 9), 3000, balance: 0);
  await add(
    eat(2026, 12, 10, 9, 1),
    1000,
    direction: TransactionDirection.inflow,
    kind: TransactionKind.fulizaDraw,
    fee: 10,
    owed: 1010,
  );
}

typedef _Figures = ({
  int? onHand,
  int netWorth,
  int? debtsFulizaOwed,
  int mpesaHeld,
  int familyAfterDebts,
  int homeMoneyOut,
});

Future<_Figures> _read(ProviderContainer c) async {
  // Screens listen; a provider only read can be paused part-way.
  c
    ..listen(onHandProvider, (_, _) {})
    ..listen(goalsOverviewProvider, (_, _) {})
    ..listen(debtsOverviewProvider, (_, _) {})
    ..listen(balancesOverviewProvider, (_, _) {})
    ..listen(mpesaFamiliesProvider, (_, _) {})
    ..listen(homePeriodViewProvider(HomePeriod.thisMonth), (_, _) {});
  final onHand = await c.read(onHandProvider.future);
  final goals = await c.read(goalsOverviewProvider.future);
  final debts = await c.read(debtsOverviewProvider.future);
  final overview = await c.read(balancesOverviewProvider.future);
  final families = await c.read(mpesaFamiliesProvider.future);
  final home = await c.read(
    homePeriodViewProvider(HomePeriod.thisMonth).future,
  );
  return (
    onHand: onHand?.totalMinor,
    netWorth: goals.netWorth.valueMinor,
    debtsFulizaOwed: debts.fulizaDebt?.owedMinor,
    mpesaHeld: overview.accounts.single.heldMinor,
    familyAfterDebts: families.single.afterDebtsMinor,
    homeMoneyOut: home.sums.outMinor,
  );
}

void main() {
  late AppDatabase db;
  late _Figures shown;
  late _Figures hidden;

  setUp(() async {
    db = openTestDatabase();
    await _seed(db);
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
    addTearDown(c.dispose);
    shown = await _read(c);
    await c.read(fulizaTrackedProvider.notifier).setTracked(false);
    c
      ..invalidate(onHandProvider)
      ..invalidate(goalsOverviewProvider)
      ..invalidate(debtsOverviewProvider)
      ..invalidate(balancesOverviewProvider)
      ..invalidate(mpesaFamiliesProvider);
    hidden = await _read(c);
  });

  test('control: with Fuliza tracked, 1,010 is owed and counted', () {
    expect(shown.debtsFulizaOwed, kes(1010));
    expect(shown.mpesaHeld, -kes(1010));
    expect(shown.netWorth, -kes(1010));
  });

  // Not adopted (owner, 20 Dec 2026, D12 split): net worth always counts
  // recent Fuliza owed; On hand, Balances and Safe to spend follow the
  // "Track Fuliza" switch. Kept as the reviewer wrote it.
  test('On hand (Home) does not change with Track Fuliza', () {
    expect(hidden.onHand, shown.onHand, reason: 'On hand $shown -> $hidden');
  });

  test('Net worth (Goals) does not change with Track Fuliza', () {
    expect(hidden.netWorth, shown.netWorth);
  });

  // Open (owner, 22 Dec 2026): whether Debts lists active Fuliza while
  // "Track Fuliza" is off. Today it is hidden, as
  // test/features/balances/fuliza_tracking_test.dart expects.
  test('Debts still carries the Fuliza owed when it is not tracked', () {
    expect(hidden.debtsFulizaOwed, shown.debtsFulizaOwed);
  });

  // Not adopted (owner, 20 Dec 2026, D12 split): net worth always counts
  // recent Fuliza owed; On hand, Balances and Safe to spend follow the
  // "Track Fuliza" switch. Kept as the reviewer wrote it.
  test("Balances: M-Pesa's held figure does not change", () {
    expect(hidden.mpesaHeld, shown.mpesaHeld);
  });

  // Not adopted (owner, 20 Dec 2026, D12 split): net worth always counts
  // recent Fuliza owed; On hand, Balances and Safe to spend follow the
  // "Track Fuliza" switch. Kept as the reviewer wrote it.
  test('M-Pesa family "after debts" does not change', () {
    expect(hidden.familyAfterDebts, shown.familyAfterDebts);
  });

  test('control: Home money out keeps the Fuliza access fee either way (so the '
      'charge stays while its debt disappears)', () {
    expect(hidden.homeMoneyOut, shown.homeMoneyOut);
  });
}
