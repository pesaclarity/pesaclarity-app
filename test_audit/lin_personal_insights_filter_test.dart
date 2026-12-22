// Lineage L1 (personal): Insights changes its accounting rules, not just its
// records, when an account is picked.
//
// `_filtered` in lib/src/features/insights/application/insights_providers.dart
// returns the journal only while no account is picked; once one is, every
// Insights figure falls back to the role path (`LedgerTotals` without a
// journal, Fuliza charges from `FulizaLedger`). Picking EVERY account selects
// exactly the same records, so every figure must stay the same.
//
// Synthetic data: one M-Pesa wallet, two Fuliza draws whose second message
// prints the owed total (30 of daily charges), repaid in December.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/insights/insights_filter.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/insights/application/insights_providers.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 20, 7);
final _november = YearMonth(2026, 11);

Future<int> _seed(AppDatabase db) async {
  final mpesa = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: DateTime.utc(2026, 10),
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
  // 30 Oct: a 1,000 payment leaves 0; Fuliza lends 1,000 (+10), owed 1,010.
  await add(eat(2026, 10, 30, 9), 1000, balance: 0);
  await add(
    eat(2026, 10, 30, 9, 1),
    1000,
    direction: TransactionDirection.inflow,
    kind: TransactionKind.fulizaDraw,
    fee: 10,
    owed: 1010,
  );
  // 2 Nov: a 100 payment, Fuliza lends 100 (+1); the message prints 1,141
  // owed, so 30 of daily charges accrued (evidence: the printed total).
  await add(eat(2026, 11, 2, 9), 100, balance: 0);
  await add(
    eat(2026, 11, 2, 9, 1),
    100,
    direction: TransactionDirection.inflow,
    kind: TransactionKind.fulizaDraw,
    fee: 1,
    owed: 1141,
  );
  // 3 Dec: 5,000 arrives and 1,141 repays Fuliza.
  await add(
    eat(2026, 12, 3, 9),
    5000,
    direction: TransactionDirection.inflow,
    kind: TransactionKind.received,
  );
  await add(
    eat(2026, 12, 3, 9, 1),
    1141,
    kind: TransactionKind.fulizaRepayment,
    balance: 3859,
    owed: 0,
  );
  return mpesa;
}

ProviderContainer _container(AppDatabase db) {
  final c = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => _now),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());

  test('picking every account keeps the November spending figure (records '
      'unchanged, rules must not change)', () async {
    final mpesa = await _seed(db);
    final c = _container(db);
    c
        .read(insightsFilterProvider.notifier)
        .setTime(InsightsTime.month(YearMonth(2026, 11)));
    final all = await c.read(insightsSummaryProvider.future);
    expect(all.current.month, _november);

    c.read(insightsFilterProvider.notifier).setAccounts({mpesa});
    final picked = await c.read(insightsSummaryProvider.future);
    expect(picked.current.month, _november);
    expect(picked.current.entryCount, all.current.entryCount);

    expect(
      picked.current.totals.feesMinor,
      all.current.totals.feesMinor,
      reason:
          'November fees: ${all.current.totals.feesMinor / 100} with no '
          'account picked (journal), ${picked.current.totals.feesMinor / 100} '
          'with the only account picked (role path)',
    );
    expect(picked.current.spendingMinor, all.current.spendingMinor);
  });

  test(
    'December figures do not change either when every account is picked',
    () async {
      final mpesa = await _seed(db);
      final c = _container(db);
      c
          .read(insightsFilterProvider.notifier)
          .setTime(InsightsTime.month(YearMonth(2026, 12)));
      final all = await c.read(insightsSummaryProvider.future);
      c.read(insightsFilterProvider.notifier).setAccounts({mpesa});
      final picked = await c.read(insightsSummaryProvider.future);
      expect(
        picked.current.totals.feesMinor,
        all.current.totals.feesMinor,
        reason:
            'December fees: ${all.current.totals.feesMinor / 100} (journal) vs '
            '${picked.current.totals.feesMinor / 100} (role path)',
      );
    },
  );

  test(
    'Financial costs (spending priorities) agree with and without the pick',
    () async {
      final mpesa = await _seed(db);
      final c = _container(db);
      c
          .read(insightsFilterProvider.notifier)
          .setTime(InsightsTime.month(YearMonth(2026, 11)));
      final all = await c.read(priorityBreakdownProvider.future);
      c.read(insightsFilterProvider.notifier).setAccounts({mpesa});
      final picked = await c.read(priorityBreakdownProvider.future);
      expect(
        picked.financialCostsMinor,
        all.financialCostsMinor,
        reason:
            'Financial costs: ${all.financialCostsMinor / 100} (journal) vs '
            '${picked.financialCostsMinor / 100} (role path)',
      );
    },
  );
}
