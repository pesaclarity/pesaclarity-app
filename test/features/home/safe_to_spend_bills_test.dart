import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/home/application/home_safe_provider.dart';
import 'package:pesaclarity/src/features/home/application/safe_to_spend_provider.dart';
import 'package:pesaclarity/src/features/ledger/application/ledger_jobs.dart';

/// Audit SB-1 and SB-2, through the app's own providers: the monthly Safe
/// to spend sets the plan's bills aside, and shows nothing while On hand
/// is unknown. Expected values are worked out by hand.
void main() {
  late AppDatabase db;
  late int food;
  late int rent;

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
    rent = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Example rent',
            type: CategoryType.expense,
          ),
        );
    // KES 30,000 a month for food: the day-to-day budget.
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
  });

  tearDown(() => db.close());

  Future<int> account({required AccountType type, int? openingMinor}) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: type == AccountType.bank ? 'Bank' : 'M-Pesa',
          type: type,
          // 1 October, EAT.
          openingDate: DateTime.utc(2026, 9, 30, 21),
          openingBalanceMinor: Value(openingMinor),
        ),
      );

  Future<void> spend(int on, DateTime at, int minor, int category) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: on,
          occurredAt: at,
          amountMinor: minor,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.till),
          categoryOverrideId: Value(category),
          source: TransactionSource.sms,
        ),
      );

  Future<ProviderContainer> at(DateTime now) async {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    await c.read(ledgerJobsProvider).run();
    return c;
  }

  Future<void> rentOn28th(int mpesa) async {
    // Rent of KES 18,000 on the 28th, from 28 October; October's and
    // November's paid.
    await DriftPlanRepository(db).saveRecurring(
      name: 'Rent',
      categoryId: rent,
      amountMinor: 1800000,
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 10, 28),
    );
    await spend(mpesa, DateTime.utc(2026, 10, 28, 7), 1800000, rent);
    await spend(mpesa, DateTime.utc(2026, 11, 28, 7), 1800000, rent);
  }

  test('SB-1: On hand 20,000, Rent 18,000 due on the 28th, food budget '
      '18,000 left: 111.11 a day, not 1,000', () async {
    // 68,000 less two rents (36,000) and 12,000 of food leaves 20,000.
    final mpesa = await account(type: AccountType.mpesa, openingMinor: 6800000);
    await rentOn28th(mpesa);
    await spend(mpesa, DateTime.utc(2026, 12, 1, 9), 1200000, food);

    // Monday 14 December 2026, 08:00 EAT: 18 days left, today included.
    final c = await at(DateTime.utc(2026, 12, 14, 5));
    final safe = (await c.read(safeToSpendTodayProvider.future))!;
    expect(safe.onHandMinor, 2000000);
    expect(safe.billsMinor, 1800000);
    expect(safe.leftThisMonthMinor, 1800000);
    expect(safe.weekdaysLeft + safe.weekendDaysLeft, 18);
    // (20,000 - 18,000) / 18 = 111.11.
    expect(safe.leftTodayMinor, 11111);
    expect(safe.leftToSpreadMinor, 200000);
    expect(monthlyDailyMinor(safe, CalendarDate(2026, 12, 14)), 11111);
  });

  test('SB-1: rent paid this month is no longer set aside; unpaid and '
      'overdue it still is', () async {
    final mpesa = await account(type: AccountType.mpesa, openingMinor: 8600000);
    await rentOn28th(mpesa);
    await spend(mpesa, DateTime.utc(2026, 12, 1, 9), 1200000, food);

    // Tuesday 29 December, December's rent unpaid: still owed.
    var c = await at(DateTime.utc(2026, 12, 29, 5));
    expect(
      (await c.read(safeToSpendTodayProvider.future))!.billsMinor,
      1800000,
    );

    // Paid on the 28th: nothing left to set aside this month.
    await spend(mpesa, DateTime.utc(2026, 12, 28, 7), 1800000, rent);
    c = await at(DateTime.utc(2026, 12, 29, 5));
    expect((await c.read(safeToSpendTodayProvider.future))!.billsMinor, 0);
  });

  test(
    'SB-2: no monthly figure while a day-to-day balance is unknown',
    () async {
      await account(type: AccountType.mpesa, openingMinor: 6800000);
      // A bank account with no opening balance and no message printing one.
      await account(type: AccountType.bank);
      final c = await at(DateTime.utc(2026, 12, 14, 5));
      expect(await c.read(safeToSpendTodayProvider.future), isNull);
    },
  );
}
