// Version 95: a day-to-day budget can show what was left of it the month
// before. One new table; nothing else changes. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/categories_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

/// Takes a current file back to version 94.
const v95Downgrades = ['DROP TABLE IF EXISTS budget_rollovers'];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v95'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('a version-94 file gains empty rollovers, nothing else', () async {
    final file = File('${dir.path}/old.sqlite');
    var db = AppDatabase(NativeDatabase(file));
    await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(name: 'Mine', type: CategoryType.expense),
        );
    final before = await db.customSelect('SELECT * FROM categories').get();
    for (final s in v95Downgrades) {
      await db.customStatement(s);
    }
    await db.customStatement('PRAGMA user_version = 94');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final after = await db.customSelect('SELECT * FROM categories').get();
    expect([for (final r in after) r.data], [for (final r in before) r.data]);
    final n = await db
        .customSelect('SELECT COUNT(*) AS n FROM budget_rollovers')
        .getSingle();
    expect(n.read<int>('n'), 0);
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.data.values.single, AppDatabase.latestSchemaVersion);
  });

  group('rollovers', () {
    late AppDatabase db;
    late DriftPlanRepository plan;
    final october = YearMonth(2026, 10);
    final november = YearMonth(2026, 11);
    final december = YearMonth(2026, 12);

    setUp(() {
      db = openTestDatabase();
      plan = DriftPlanRepository(db, clock: () => DateTime.utc(2026, 12, 16));
    });
    tearDown(() => db.close());

    Future<int> category(String key) async => (await (db.select(
      db.categories,
    )..where((c) => c.key.equals(key))).getSingle()).id;

    test('count from their month, and add to no plan', () async {
      final eating = await category('eating_out');
      await db
          .into(db.recurring)
          .insert(
            RecurringCompanion.insert(
              name: 'Budget',
              categoryId: Value(eating),
              amountMinor: 500000,
              frequency: RecurrenceFrequency.monthly,
              startDate: DateTime.utc(2026, 10),
            ),
          );
      final before = (await plan.monthPlan(december)).dayToDayBudgetMinor;
      await plan.setRollover(categoryId: eating, month: december, on: true);

      final dec = await plan.monthPlan(december);
      expect(dec.rollsOver(eating), isTrue);
      expect(dec.dayToDayBudgetMinor, before);
      expect((await plan.monthPlan(november)).rollsOver(eating), isFalse);
    });

    test('turning off from a later month keeps earlier months, and turning '
        'on twice adds nothing', () async {
      final eating = await category('eating_out');
      await plan.setRollover(categoryId: eating, month: october, on: true);
      await plan.setRollover(categoryId: eating, month: november, on: true);
      expect(await db.select(db.budgetRollovers).get(), hasLength(1));

      await plan.setRollover(categoryId: eating, month: december, on: false);
      expect((await plan.monthPlan(november)).rollsOver(eating), isTrue);
      expect((await plan.monthPlan(december)).rollsOver(eating), isFalse);
      final row = await db.select(db.budgetRollovers).getSingle();
      expect(row.toMonth, november.key);

      // Off from the month it began leaves nothing behind.
      await plan.setRollover(categoryId: eating, month: october, on: false);
      expect(await db.select(db.budgetRollovers).get(), isEmpty);
    });

    test('are refused for a bill', () async {
      final rent = await category('rent');
      expect(
        () => plan.setRollover(categoryId: rent, month: december, on: true),
        throwsArgumentError,
      );
    });

    test('an archived budget does not roll over', () async {
      final eating = await category('eating_out');
      await plan.setRollover(categoryId: eating, month: november, on: true);
      await plan.archiveBudget(categoryId: eating, month: december);
      expect((await plan.monthPlan(december)).rollsOver(eating), isFalse);
      expect((await plan.monthPlan(november)).rollsOver(eating), isTrue);
    });

    test('go with a deleted subcategory', () async {
      final eating = await category('eating_out');
      final market = await DriftCategoriesRepository(db).create(
        name: 'Market',
        type: CategoryType.expense,
        isDailySpending: true,
        parentId: eating,
      );
      await plan.setRollover(categoryId: market, month: december, on: true);
      await DriftCategoriesRepository(db).deleteSubcategory(market);
      expect(await db.select(db.budgetRollovers).get(), isEmpty);
    });
  });
}
