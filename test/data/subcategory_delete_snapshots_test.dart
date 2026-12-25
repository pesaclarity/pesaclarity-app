// Deleting a subcategory never deletes the month-end results frozen for
// it: they keep their figures and still read under its old name, while
// everything live moves to the parent. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/categories_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftCategoriesRepository categories;
  late int transport;
  late int uber;

  setUp(() async {
    db = openTestDatabase();
    categories = DriftCategoriesRepository(db);
    transport = await categories.create(
      name: 'Example transport',
      type: CategoryType.expense,
    );
    uber = await categories.create(
      name: 'Example rides',
      type: CategoryType.expense,
      parentId: transport,
    );
  });

  Future<void> freeze(int? categoryId, int planned, int actual) => db
      .into(db.budgetSnapshots)
      .insert(
        BudgetSnapshotsCompanion.insert(
          month: YearMonth(2026, 10).key,
          categoryId: Value(categoryId),
          plannedMinor: planned,
          actualMinor: actual,
          frozenAt: DateTime.utc(2026, 11, 2),
        ),
      );

  test('October frozen with Rides 3,000 of 4,000: after the delete, the '
      'row and its name are kept', () async {
    await freeze(transport, 600000, 550000);
    await freeze(uber, 400000, 300000);

    await categories.deleteSubcategory(uber);

    final frozen = (await DriftPlanRepository(db)
        .snapshot(YearMonth(2026, 10)))!;
    final byCategory = {
      for (final c in frozen.categories)
        c.categoryId: (c.plannedMinor, c.actualMinor),
    };
    expect(byCategory, {transport: (600000, 550000), uber: (400000, 300000)});
    // The row still names it, archived so it is never offered again.
    final kept = await (db.select(
      db.categories,
    )..where((c) => c.id.equals(uber))).getSingle();
    expect(kept.name, 'Example rides');
    expect(kept.archivedAt, isNotNull);
  });

  test('a subcategory with no frozen results is removed as before', () async {
    await categories.deleteSubcategory(uber);
    final left = await (db.select(
      db.categories,
    )..where((c) => c.id.equals(uber))).getSingleOrNull();
    expect(left, isNull);
  });
}
