import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/income/income_sources.dart';
import 'package:pesaclarity/src/features/ask/application/ask_providers.dart';
import 'package:pesaclarity/src/features/home/application/home_safe_provider.dart';
import 'package:pesaclarity/src/features/home/application/safe_to_spend_provider.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';
import 'package:pesaclarity/src/features/ledger/application/ledger_jobs.dart';

/// Audit SB-4: the daily notification and Ask read the figure Home's card
/// shows, whichever plan Home uses. They read the monthly plan alone
/// before, so with no budget they had no figure while Home showed one.
void main() {
  late AppDatabase db;
  late int food;
  late int mpesa;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    food = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Example food',
            type: CategoryType.expense,
            isDailySpending: const Value(true),
          ),
        );
    mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 11, 30, 21),
            openingBalanceMinor: const Value(1000000),
          ),
        );
    // KES 500 of food on Monday 14 December.
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: DateTime.utc(2026, 12, 14, 6),
            amountMinor: 50000,
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.till),
            categoryOverrideId: Value(food),
            source: TransactionSource.sms,
          ),
        );
  });

  tearDown(() => db.close());

  Future<ProviderContainer> at(Set<IncomeSource> sources) async {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        // Monday 14 December 2026, 10:00 EAT.
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 14, 7)),
      ],
    );
    addTearDown(c.dispose);
    await c.read(incomeSourcesProvider.notifier).choose(sources);
    await c.read(ledgerJobsProvider).run();
    return c;
  }

  test(
    'no budget: Home plans to the next money, and Ask says the same',
    () async {
      final c = await at({IncomeSource.business});
      expect(await c.read(safeToSpendTodayProvider.future), isNull);
      final untilNext = (await c.read(untilNextMoneyProvider.future))!;
      expect(untilNext.balanceUnknown, isFalse);

      final today = (await c.read(homeSafeTodayProvider.future))!;
      expect(today.leftTodayMinor, untilNext.leftTodayMinor);
      expect(today.overTodayMinor, untilNext.overTodayMinor);
      // (10,000 less the 10% buffer) over 30 days is 300 a day; 500 spent
      // today leaves nothing, 200 over.
      expect(today.leftTodayMinor, 0);
      expect(today.overTodayMinor, 20000);

      final ask = (await c.read(askDataSourceProvider).safeToSpend())!;
      expect(ask.leftTodayMinor, untilNext.leftTodayMinor);
    },
  );

  test('a salary alone with a budget: the monthly figure', () async {
    await db
        .into(db.recurring)
        .insert(
          RecurringCompanion.insert(
            name: 'Food',
            categoryId: Value(food),
            amountMinor: 3000000,
            frequency: RecurrenceFrequency.monthly,
            startDate: DateTime.utc(2026),
          ),
        );
    final c = await at({IncomeSource.salary});
    final monthly = (await c.read(safeToSpendTodayProvider.future))!;
    final today = (await c.read(homeSafeTodayProvider.future))!;
    expect(today.leftTodayMinor, monthly.leftTodayMinor);
    final ask = (await c.read(askDataSourceProvider).safeToSpend())!;
    expect(ask.leftTodayMinor, monthly.leftTodayMinor);
  });
}
