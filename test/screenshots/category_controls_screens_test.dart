// Mockup 07 A and B (Reorganise, Move) and the merge preview, approved,
// with synthetic data, for the accessibility check and
// docs/audit/screenshots.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/payees/presentation/categories_screen.dart';
import 'package:pesaclarity/src/features/payees/presentation/category_controls.dart';

import '../helpers/test_app.dart';
import 'harness.dart';

Future<(Widget, Map<String, int>)> _app(
  WidgetTester tester,
  Widget Function(Map<String, int>) home,
) async {
  final db = openTestDatabase();
  final ids = (await tester.runAsync(() async {
    // A fresh database's seeded categories make way for the mockup's.
    await db.customStatement(
      'DELETE FROM categories WHERE is_system = 0 AND parent_id IS NOT NULL',
    );
    await db.customStatement('DELETE FROM categories WHERE is_system = 0');
    final ids = <String, int>{};
    Future<int> add(String name, [String? parent]) async => ids[name] = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: name,
            type: CategoryType.expense,
            parentId: Value(parent == null ? null : ids[parent]),
          ),
        );
    await add('Housing');
    for (final n in ['Rent', 'Electricity', 'Water']) {
      await add(n, 'Housing');
    }
    await add('Transport');
    for (final n in ['Matatu and boda', 'Fuel']) {
      await add(n, 'Transport');
    }
    await add('Food');
    await add('Groceries', 'Food');
    await add('Eating out');
    await db
        .into(db.budgetItems)
        .insert(
          BudgetItemsCompanion.insert(
            month: 202612,
            name: 'Fuel',
            categoryId: Value(ids['Fuel']),
            amountMinor: 400000,
            kind: BudgetItemKind.oneOff,
          ),
        );
    return ids;
  }))!;
  return (
    ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: shotApp(home(ids)),
    ),
    ids,
  );
}

void main() {
  screenshot('categories-reorganise', (tester) async {
    final (app, _) = await _app(
      tester,
      (_) => const CategoryReorganiseScreen(),
    );
    await tester.pumpWidget(app);
    await settleFrames(tester);
    await snap(tester);
  });
  screenshot('categories-move', (tester) async {
    final (app, ids) = await _app(
      tester,
      (ids) => CategoryScreen(categoryId: ids['Fuel']!),
    );
    await tester.pumpWidget(app);
    await settleFrames(tester);
    await tester.tap(find.byKey(Key('subcategory-${ids['Fuel']}')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('subcategory-move')));
    await settleFrames(tester);
    await snap(tester);
  });
  screenshot('categories-merge', (tester) async {
    final (app, ids) = await _app(
      tester,
      (ids) => CategoryScreen(categoryId: ids['Eating out']!),
    );
    await tester.pumpWidget(app);
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('category-more')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('category-merge')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('merge-into')));
    await settleFrames(tester);
    await tester.tap(find.byKey(Key('merge-into-${ids['Food']}')));
    await settleFrames(tester);
    await snap(tester);
  });
}
