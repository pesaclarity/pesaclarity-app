// Version 93: money moved between day-to-day budgets for one month only.
// A new table; nothing else changes. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/categories_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

/// Takes a current file back to version 92.
const v93Downgrades = ['DROP TABLE IF EXISTS budget_moves'];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v93'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('a version-92 file gains an empty moves table, nothing else', () async {
    final file = File('${dir.path}/old.sqlite');
    var db = AppDatabase(NativeDatabase(file));
    await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(name: 'Mine', type: CategoryType.expense),
        );
    final before = await db.customSelect('SELECT * FROM categories').get();
    for (final s in v93Downgrades) {
      await db.customStatement(s);
    }
    await db.customStatement('PRAGMA user_version = 92');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final after = await db.customSelect('SELECT * FROM categories').get();
    expect([for (final r in after) r.data], [for (final r in before) r.data]);
    final n = await db
        .customSelect('SELECT COUNT(*) AS n FROM budget_moves')
        .getSingle();
    expect(n.read<int>('n'), 0);
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.data.values.single, AppDatabase.latestSchemaVersion);
  });

  group('moves', () {
    late AppDatabase db;
    late DriftPlanRepository plan;
    final december = YearMonth(2026, 12);

    Future<int> category(String key) async => (await (db.select(
      db.categories,
    )..where((c) => c.key.equals(key))).getSingle()).id;

    setUp(() {
      db = openTestDatabase();
      plan = DriftPlanRepository(db, clock: () => DateTime.utc(2026, 12, 16));
    });
    tearDown(() => db.close());

    test('count in their month, and undo keeps the row', () async {
      final groceries = await category('groceries');
      final eating = await category('eating_out');
      final id = await plan.moveBetweenBudgets(
        month: december,
        fromCategoryId: groceries,
        toCategoryId: eating,
        amountMinor: 40000,
      );
      expect((await plan.monthPlan(december)).movedInto(eating), 40000);
      expect((await plan.monthPlan(december.next)).moved, isEmpty);

      await plan.undoMove(id);
      expect((await plan.monthPlan(december)).moved, isEmpty);
      final rows = await db.select(db.budgetMoves).get();
      expect(rows.single.undoneAt, isNotNull);
    });

    test('are refused to or from a bill, or for nothing', () async {
      final groceries = await category('groceries');
      final rent = await category('rent');
      expect(
        () => plan.moveBetweenBudgets(
          month: december,
          fromCategoryId: groceries,
          toCategoryId: rent,
          amountMinor: 100,
        ),
        throwsArgumentError,
      );
      expect(
        () => plan.moveBetweenBudgets(
          month: december,
          fromCategoryId: groceries,
          toCategoryId: groceries,
          amountMinor: 100,
        ),
        throwsArgumentError,
      );
      expect(
        () => plan.moveBetweenBudgets(
          month: december,
          fromCategoryId: groceries,
          toCategoryId: rent,
          amountMinor: 0,
        ),
        throwsArgumentError,
      );
      expect(await db.select(db.budgetMoves).get(), isEmpty);
    });

    test('a deleted subcategory hands its moves to its parent', () async {
      final groceries = await category('groceries');
      final eating = await category('eating_out');
      final categories = DriftCategoriesRepository(db);
      final market = await categories.create(
        name: 'Market',
        type: CategoryType.expense,
        isDailySpending: true,
        parentId: eating,
      );
      await plan.moveBetweenBudgets(
        month: december,
        fromCategoryId: groceries,
        toCategoryId: market,
        amountMinor: 40000,
      );
      // Between it and its own parent: nothing once they are one.
      await plan.moveBetweenBudgets(
        month: december,
        fromCategoryId: eating,
        toCategoryId: market,
        amountMinor: 10000,
      );

      await categories.deleteSubcategory(market);
      final moved = (await plan.monthPlan(december)).moved;
      expect(moved, {groceries: -40000, eating: 40000});
    });
  });
}
