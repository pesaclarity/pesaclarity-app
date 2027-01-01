// Audit E13: Home's On hand, Safe to spend and Until next money worked On
// hand out three ways (lines not tracked, other spaces' money, stale
// reads). Now one calculation. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/home/application/home_safe_provider.dart';
import 'package:pesaclarity/src/features/home/application/safe_to_spend_provider.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        // Monday 26 October 2026, 08:00 EAT.
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 26, 5)),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test('Home, Safe to spend and Until next money start from one On hand, '
      'dollars with no rate left out', () async {
    final food = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Food',
            type: CategoryType.expense,
            isDailySpending: const Value(true),
          ),
        );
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
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026),
            openingBalanceMinor: const Value(1000000),
          ),
        );
    final dollars = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Dollar account',
            type: AccountType.bank,
            currency: const Value('USD'),
            openingDate: DateTime.utc(2026),
            openingBalanceMinor: const Value(100000),
            openingBalanceSource: const Value(BalanceSource.userSet),
          ),
        );

    container
      ..listen(onHandProvider, (_, _) {})
      ..listen(safeToSpendTodayProvider, (_, _) {})
      ..listen(untilNextMoneyProvider, (_, _) {})
      ..listen(homeSafeTodayProvider, (_, _) {});
    final onHand = (await container.read(onHandProvider.future))!;
    // KES 10,000; USD 1,000 has no rate here, so it is not added as
    // KES 1,000.
    expect(onHand.totalMinor, 1000000);
    expect(onHand.leftOutAccountIds, {dollars});

    // HX-30, D-30: with the dollars left out On hand is only a part, so
    // neither Safe to spend nor Until next money works a figure from it.
    // (This test expected a Safe to spend figure from the part before.)
    expect(onHand.partial, isTrue);
    expect(await container.read(safeToSpendTodayProvider.future), isNull);
    final until = (await container.read(untilNextMoneyProvider.future))!;
    expect(until.onHandMinor, onHand.spendableMinor);
    expect(until.noFigure, isTrue);
    expect(until.dailyMinor, 0);
    expect([for (final a in until.withoutRate) a.name], ['Dollar account']);
    expect([for (final a in until.withoutRate) a.currency], ['USD']);
    expect(await container.read(homeSafeTodayProvider.future), isNull);

    // Left out of On hand on purpose, the dollars no longer hold it back.
    await (db.update(db.accounts)..where((a) => a.id.equals(dollars))).write(
      const AccountsCompanion(countsOnHand: Value(false)),
    );
    await pumpEventQueue();
    final after = (await container.read(onHandProvider.future))!;
    expect(after.complete, isTrue);
    final safe = (await container.read(safeToSpendTodayProvider.future))!;
    expect(safe.onHandMinor, after.spendableMinor);
    final untilAfter = (await container.read(untilNextMoneyProvider.future))!;
    expect(untilAfter.noFigure, isFalse);
    expect(untilAfter.withoutRate, isEmpty);
  });
}
