// Version 94: parts of a day-to-day budget, and archived budgets. Two new
// tables; nothing else changes. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/categories_repository.dart';
import 'package:pesaclarity/src/data/repositories/category_controls_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

/// Takes a current file back to version 93.
const v94Downgrades = [
  'DROP TABLE IF EXISTS budget_parts',
  'DROP TABLE IF EXISTS budget_archives',
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v94'));
  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'a version-93 file gains empty parts and archives, nothing else',
    () async {
      final file = File('${dir.path}/old.sqlite');
      var db = AppDatabase(NativeDatabase(file));
      await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(
              name: 'Mine',
              type: CategoryType.expense,
            ),
          );
      final before = await db.customSelect('SELECT * FROM categories').get();
      for (final s in v94Downgrades) {
        await db.customStatement(s);
      }
      await db.customStatement('PRAGMA user_version = 93');
      await db.close();

      db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final after = await db.customSelect('SELECT * FROM categories').get();
      expect([for (final r in after) r.data], [for (final r in before) r.data]);
      for (final table in ['budget_parts', 'budget_archives']) {
        final n = await db
            .customSelect('SELECT COUNT(*) AS n FROM $table')
            .getSingle();
        expect(n.read<int>('n'), 0, reason: table);
      }
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.data.values.single, AppDatabase.latestSchemaVersion);
    },
  );

  late AppDatabase db;
  late DriftPlanRepository plan;
  late DriftCategoriesRepository categories;
  final november = YearMonth(2026, 11);
  final december = YearMonth(2026, 12);

  Future<int> category(String key) async => (await (db.select(
    db.categories,
  )..where((c) => c.key.equals(key))).getSingle()).id;

  Future<int> sub(String name, int parent) => categories.create(
    name: name,
    type: CategoryType.expense,
    isDailySpending: true,
    parentId: parent,
  );

  Future<void> monthly(int categoryId, int minor) => db
      .into(db.recurring)
      .insert(
        RecurringCompanion.insert(
          name: 'Budget',
          categoryId: Value(categoryId),
          amountMinor: minor,
          frequency: RecurrenceFrequency.monthly,
          startDate: DateTime.utc(2026, 10),
        ),
      );

  group('parts', () {
    setUp(() {
      db = openTestDatabase();
      plan = DriftPlanRepository(db, clock: () => DateTime.utc(2026, 12, 16));
      categories = DriftCategoriesRepository(db);
    });
    tearDown(() => db.close());

    test('count from their month, and never add to the budget', () async {
      final transport = await category('transport');
      await monthly(transport, 1200000);
      final uber = await sub('Uber', transport);
      await plan.savePart(
        categoryId: uber,
        amountMinor: 400000,
        month: december,
      );

      final dec = await plan.monthPlan(december);
      expect(dec.partsOf(transport).single.amountMinor, 400000);
      expect(dec.partsOf(transport).single.parentId, transport);
      expect((await plan.monthPlan(november)).parts, isEmpty);
      // The budget plans what it did.
      expect(
        dec.lines.where((l) => l.categoryId == transport).single.amountMinor,
        1200000,
      );
    });

    test('a change from a later month leaves earlier months as they were, '
        'and removing ends it', () async {
      final transport = await category('transport');
      final uber = await sub('Uber', transport);
      final id = await plan.savePart(
        categoryId: uber,
        amountMinor: 400000,
        month: november,
      );
      final changed = await plan.savePart(
        id: id,
        categoryId: uber,
        amountMinor: 500000,
        month: december,
      );
      expect(changed, isNot(id));
      expect(
        (await plan.monthPlan(november)).partsOf(transport).single.amountMinor,
        400000,
      );
      expect(
        (await plan.monthPlan(december)).partsOf(transport).single.amountMinor,
        500000,
      );

      // Changed again in its own month: in place.
      expect(
        await plan.savePart(
          id: changed,
          categoryId: uber,
          amountMinor: 450000,
          month: december,
        ),
        changed,
      );

      await plan.removePart(changed, from: december);
      expect((await plan.monthPlan(december)).parts, isEmpty);
      expect((await plan.monthPlan(november)).parts, hasLength(1));
    });

    test('are refused for a top-level category, a bill or nothing', () async {
      final transport = await category('transport');
      final rent = await category('rent');
      final flat = await categories.create(
        name: 'Flat',
        type: CategoryType.expense,
        parentId: rent,
      );
      for (final id in [transport, flat]) {
        expect(
          () =>
              plan.savePart(categoryId: id, amountMinor: 100, month: december),
          throwsArgumentError,
        );
      }
      final uber = await sub('Uber', transport);
      expect(
        () => plan.savePart(categoryId: uber, amountMinor: 0, month: december),
        throwsArgumentError,
      );
      expect(await db.select(db.budgetParts).get(), isEmpty);
    });

    test('go with a deleted subcategory, and follow a merge', () async {
      final transport = await category('transport');
      final uber = await sub('Uber', transport);
      final bolt = await sub('Bolt', transport);
      final matatu = await sub('Matatu', transport);
      await plan.savePart(categoryId: uber, amountMinor: 100, month: december);
      await plan.savePart(categoryId: bolt, amountMinor: 200, month: december);

      await categories.deleteSubcategory(uber);
      await CategoryControlsRepository(db)
          .merge(bolt, matatu, at: DateTime.utc(2026, 12, 16));
      final parts = (await plan.monthPlan(december)).partsOf(transport);
      expect(
        [for (final p in parts) (p.categoryId, p.amountMinor)],
        [(matatu, 200)],
      );
    });
  });

  group('archives', () {
    setUp(() {
      db = openTestDatabase();
      plan = DriftPlanRepository(db, clock: () => DateTime.utc(2026, 12, 16));
      categories = DriftCategoriesRepository(db);
    });
    tearDown(() => db.close());

    test(
      'plan nothing from their month, keep the lines, and restore',
      () async {
        final eating = await category('eating_out');
        await monthly(eating, 500000);
        final before = (await plan.monthPlan(december)).dayToDayBudgetMinor;
        final id = await plan.archiveBudget(
          categoryId: eating,
          month: december,
        );

        final dec = await plan.monthPlan(december);
        expect(dec.lines.where((l) => l.categoryId == eating), isEmpty);
        expect(dec.dayToDayBudgetMinor, before - 500000);
        expect(dec.archives.single.categoryId, eating);
        // Earlier months keep it.
        expect(
          (await plan.monthPlan(november)).lines
              .where((l) => l.categoryId == eating),
          hasLength(1),
        );
        expect(await db.select(db.recurring).get(), hasLength(1));

        await plan.restoreBudget(id);
        expect((await plan.monthPlan(december)).dayToDayBudgetMinor, before);
        final rows = await db.select(db.budgetArchives).get();
        expect(rows.single.restoredAt, isNotNull);
      },
    );

    test('are refused for a bill', () async {
      final rent = await category('rent');
      expect(
        () => plan.archiveBudget(categoryId: rent, month: december),
        throwsArgumentError,
      );
    });

    test('planning in one again restores it', () async {
      final eating = await category('eating_out');
      await monthly(eating, 500000);
      await plan.archiveBudget(categoryId: eating, month: december);
      await plan.restoreBudgetsOf(eating);
      expect(
        (await plan.monthPlan(december)).lines
            .where((l) => l.categoryId == eating),
        hasLength(1),
      );
    });

    test('go with a deleted subcategory', () async {
      final eating = await category('eating_out');
      final market = await sub('Market', eating);
      await plan.archiveBudget(categoryId: market, month: december);
      await categories.deleteSubcategory(market);
      expect(await db.select(db.budgetArchives).get(), isEmpty);
    });
  });
}
