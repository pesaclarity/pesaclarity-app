// Phase 1, NW-4 (doc 22): "How much do I owe?" has one answer. Fuliza
// 1,010 owed on M-Pesa, a 50,000 bank loan in Debts and 30,000 borrowed
// that no debt holds: Debts, Goals, Ask and the query layer all show
// 81,010. Before, Ask and Debts counted the register only (50,000), and
// Debts added debts in other currencies as if they were shillings.
// Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/debts/what_you_owe.dart';
import 'package:pesaclarity/src/features/ask/application/ask_providers.dart';
import 'package:pesaclarity/src/features/debts/application/debts_overview_provider.dart';
import 'package:pesaclarity/src/features/goals/application/goals_overview_provider.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 20, 7);

Future<void> _seed(AppDatabase db, {String loanCurrency = 'KES'}) async {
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
  final loans = (await (db.select(
    db.categories,
  )..where((c) => c.key.equals('loan_repayment'))).getSingle()).id;
  Future<void> add(
    DateTime at,
    int shillings, {
    TransactionDirection direction = TransactionDirection.outflow,
    TransactionKind kind = TransactionKind.till,
    int fee = 0,
    int? balance,
    int? owed,
    int? category,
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
          categoryOverrideId: Value(category),
          source: TransactionSource.sms,
        ),
      );
  // 30,000 borrowed, linked to no debt, spent along with 2,000 more.
  await add(
    eat(2026, 12, 3, 9),
    30000,
    direction: TransactionDirection.inflow,
    kind: TransactionKind.received,
    balance: 30000,
    category: loans,
  );
  await add(eat(2026, 12, 10, 9), 31000, balance: 0);
  await add(
    eat(2026, 12, 10, 9, 1),
    1000,
    direction: TransactionDirection.inflow,
    kind: TransactionKind.fulizaDraw,
    fee: 10,
    owed: 1010,
  );
  await db
      .into(db.debts)
      .insert(
        DebtsCompanion.insert(
          lender: 'Example Bank',
          type: DebtType.bankLoan,
          startingBalanceMinor: kes(50000),
          currency: Value(loanCurrency),
        ),
      );
}

void main() {
  late AppDatabase db;
  late ProviderContainer c;

  setUp(() {
    db = openTestDatabase();
    c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
    addTearDown(c.dispose);
    c
      ..listen(goalsOverviewProvider, (_, _) {})
      ..listen(debtsOverviewProvider, (_, _) {});
  });
  tearDown(() => db.close());

  test('NW-4: Debts, Goals and Ask all owe 81,010', () async {
    await _seed(db);
    final debts = (await c.read(debtsOverviewProvider.future)).owed;
    final goals = await c.read(goalsOverviewProvider.future);
    final asked = await c.read(askDataSourceProvider).debts();

    expect(debts.totalMinor, kes(81010));
    expect(goals.owed.totalMinor, kes(81010));
    expect(asked.fold(0, (s, l) => s + l.amountMinor), kes(81010));
    expect(
      [for (final l in debts.lines) (l.kind, l.minor)],
      [
        (OwedKind.debt, kes(50000)),
        (OwedKind.fuliza, kes(1010)),
        (OwedKind.borrowed, kes(30000)),
      ],
    );
    // Net worth takes the Fuliza owed off M-Pesa's balance, and the rest
    // as debts: the same 81,010 either way.
    expect(goals.netWorth.debtsMinor, kes(80000));
    expect(goals.netWorth.valueMinor, -kes(81010));
  });

  test('NW-4: a debt in a currency with no rate is left out and named, not '
      'added as shillings', () async {
    await _seed(db, loanCurrency: 'XYZ');
    final owed = (await c.read(debtsOverviewProvider.future)).owed;
    expect(owed.totalMinor, kes(31010));
    expect(owed.leftOutCurrencies, {'XYZ'});
    expect(owed.isComplete, isFalse);
  });
}
