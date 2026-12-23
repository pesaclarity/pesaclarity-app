// DB-23: merging a day-to-day budget that was archived from a month never
// brings its retired budget back to life in the category it merged into,
// never retires that category's own budget, and undo puts every row back.
// Hand-worked figures. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/category_controls_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart' as plan;
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 20, 9);
final _october = YearMonth(2026, 10);
final _november = YearMonth(2026, 11);
final _december = YearMonth(2026, 12);

void main() {
  late AppDatabase db;
  late DriftPlanRepository plans;
  late int snacks;
  late int food;

  Future<int> dayToDay(String name) => db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          name: name,
          type: CategoryType.expense,
          isDailySpending: const Value(true),
        ),
      );

  Future<Map<int?, int>> planned(YearMonth month) async => {
    for (final c in MonthReview.of(
      await plans.monthPlan(month),
      const [],
    ).categories)
      if (c.plannedMinor > 0) c.categoryId: c.plannedMinor,
  };

  setUp(() async {
    db = openTestDatabase();
    plans = DriftPlanRepository(db);
    snacks = await dayToDay('Example snacks');
    food = await dayToDay('Example food');
    // Snacks 10,000 a month and Food 8,000 a month, both from October.
    await plans.saveRecurring(
      name: 'Snacks',
      categoryId: snacks,
      amountMinor: 1000000,
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 10, 1),
    );
    await plans.saveRecurring(
      name: 'Food',
      categoryId: food,
      amountMinor: 800000,
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 10, 1),
    );
    // A one-off 1,500 for snacks in October only.
    await plans.saveBudgetItem(
      plan.BudgetItem(
        month: _october,
        categoryId: snacks,
        name: 'Party snacks',
        amountMinor: 150000,
        kind: BudgetItemKind.oneOff,
      ),
    );
    // Snacks is archived from December.
    await plans.archiveBudget(categoryId: snacks, month: _december);
  });

  test('a merge leaves the retired Snacks budget retired: December plans '
      'Food 8,000, not 18,000', () async {
    expect(await planned(_december), {food: 800000});
    expect(await planned(_november), {snacks: 1000000, food: 800000});

    final merge = await CategoryControlsRepository(db)
        .merge(snacks, food, at: _now);

    // Food keeps its own 8,000; the archived 10,000 does not come back.
    expect(await planned(_december), {food: 800000});
    // The one-off from before the archive moves with the merge:
    // October plans 10,000 (Snacks' monthly line, kept with its archive)
    // and Food 8,000 + 1,500.
    expect(await planned(_october), {snacks: 1000000, food: 950000});
    // The archive is still Snacks' and still live.
    final archive = await db.select(db.budgetArchives).getSingle();
    expect(archive.categoryId, snacks);
    expect(archive.restoredAt, isNull);

    await CategoryControlsRepository(db).undoMerge(merge, at: _now);
    expect(await planned(_december), {food: 800000});
    expect(await planned(_october), {snacks: 1150000, food: 800000});
    expect(await planned(_november), {snacks: 1000000, food: 800000});
  });

  test(
    'a merge of a budget never archived moves every line, as before',
    () async {
      final drinks = await dayToDay('Example drinks');
      await plans.saveRecurring(
        name: 'Drinks',
        categoryId: drinks,
        amountMinor: 200000,
        frequency: RecurrenceFrequency.monthly,
        startDate: CalendarDate(2026, 10, 1),
      );
      await CategoryControlsRepository(db).merge(drinks, food, at: _now);
      // Food 8,000 + Drinks 2,000.
      expect(await planned(_december), {food: 1000000});
    },
  );
}
