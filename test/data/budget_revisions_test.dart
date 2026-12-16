// SC-9 (D-7): original vs revised budgets. Revisions are append-only and
// never change the plan's amounts. Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/plan/month_snapshot.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart' as plan;
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftPlanRepository repo;
  final october = YearMonth(2026, 10);
  setUp(() {
    db = openTestDatabase();
    repo = DriftPlanRepository(db, clock: () => DateTime.utc(2026, 10, 10));
  });
  tearDown(() => db.close());

  Future<int> food() async => (await db.select(db.categories).get())
      .firstWhere((c) => c.key == 'groceries')
      .id;

  test(
    'a changed amount is kept as a revision; the same amount is not',
    () async {
      final cat = await food();
      final item = plan.BudgetItem(
        month: october,
        name: 'Food',
        amountMinor: 1000000,
        kind: BudgetItemKind.oneOff,
        categoryId: cat,
      );
      final id = await repo.saveBudgetItem(item);
      final stored = plan.BudgetItem(
        id: id,
        month: october,
        name: 'Food',
        amountMinor: 1200000,
        kind: BudgetItemKind.oneOff,
        categoryId: cat,
      );
      await repo.saveBudgetItem(stored);
      await repo.saveBudgetItem(stored);
      final revisions = await repo.revisions(october);
      expect(revisions, hasLength(1));
      expect(revisions.single.previousMinor, 1000000);
      expect(revisions.single.amountMinor, 1200000);
      final row = await db.select(db.budgetItems).getSingle();
      expect(row.amountMinor, 1200000);
    },
  );

  test('a frozen month keeps the original beside the revised plan', () async {
    final cat = await food();
    final id = await repo.saveBudgetItem(
      plan.BudgetItem(
        month: october,
        name: 'Food',
        amountMinor: 1000000,
        kind: BudgetItemKind.oneOff,
        categoryId: cat,
      ),
    );
    await repo.saveBudgetItem(
      plan.BudgetItem(
        id: id,
        month: october,
        name: 'Food',
        amountMinor: 1400000,
        kind: BudgetItemKind.oneOff,
        categoryId: cat,
      ),
    );
    await repo.saveSnapshot(
      MonthSnapshot(
        month: october,
        frozenAt: DateTime.utc(2026, 11, 2),
        categories: [
          CategorySnapshot(
            categoryId: cat,
            plannedMinor: 1400000,
            actualMinor: 1500000,
          ),
          const CategorySnapshot(
            categoryId: null,
            plannedMinor: 0,
            actualMinor: 2000,
          ),
        ],
        carriedArrears: const [],
      ),
    );
    final rows = await db.select(db.budgetSnapshots).get();
    final f = rows.singleWhere((r) => r.categoryId == cat);
    expect(f.plannedMinor, 1400000);
    expect(f.originalPlannedMinor, 1000000);
    expect(
      rows.singleWhere((r) => r.categoryId == null).originalPlannedMinor,
      isNull,
    );
  });
}
