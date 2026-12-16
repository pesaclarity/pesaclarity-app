// Settings › Categories: reorganise, move, merge with undo, archive and
// restore, through the screens. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/payees/presentation/categories_screen.dart';
import 'package:pesaclarity/src/features/payees/presentation/category_controls.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/goals_harness.dart' show settle;
import '../../helpers/test_app.dart' show testAppWidgets;

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<int> mine(String name, {int? parentId}) => db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          name: name,
          type: CategoryType.expense,
          parentId: Value(parentId),
        ),
      );

  Future<Category> row(int id) =>
      (db.select(db.categories)..where((c) => c.id.equals(id))).getSingle();

  Future<void> open(WidgetTester tester, Widget home) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(theme: AppTheme.light, home: home),
      ),
    );
    await settle(tester);
  }

  testAppWidgets('a drag reorders subcategories and the order is kept', (
    tester,
  ) async {
    final (parent, a, b, c) = (await tester.runAsync(() async {
      final p = await mine('Aaa errands');
      return (
        p,
        await mine('Courier', parentId: p),
        await mine('Parcels', parentId: p),
        await mine('Stamps', parentId: p),
      );
    }))!;
    await open(tester, const CategoryReorganiseScreen());
    expect(find.text('Drag to reorder · tap to move'), findsOneWidget);
    final handle = find.byKey(Key('reorganise-handle-$a'));
    await tester.ensureVisible(handle);
    await settle(tester);
    final rowHeight = tester
        .getSize(find.byKey(Key('reorganise-row-$a')))
        .height;
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 15; i++) {
      await gesture.moveBy(Offset(0, rowHeight * 1.5 / 15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await settle(tester);
    final positions = await tester.runAsync(
      () async => [
        for (final id in [a, b, c]) (await row(id)).position,
      ],
    );
    expect(positions, [1, 0, 2]);
    expect((await tester.runAsync(() => row(parent)))!.position, isNull);
  });

  testAppWidgets('move greys out what cannot hold it, with the reason', (
    tester,
  ) async {
    final (parent, child) = (await tester.runAsync(() async {
      final p = await mine('Aaa errands');
      return (p, await mine('Courier', parentId: p));
    }))!;
    await open(tester, CategoryScreen(categoryId: parent));
    await tester.tap(find.byKey(const Key('category-more')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('category-move')));
    await settle(tester);
    expect(find.text('Move Aaa errands under'), findsOneWidget);
    // It has a subcategory: every parent is refused, with why.
    expect(find.text('It has subcategories of its own'), findsWidgets);
    final housing = find.byKey(Key('move-to-$child'));
    expect(tester.widget<ListTile>(housing).enabled, isFalse);
    expect(find.text('Subcategories cannot hold subcategories'), findsOne);
    // Already top level: nothing to move.
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('move-confirm')))
          .onPressed,
      isNull,
    );
  });

  testAppWidgets('a subcategory moves to the top level', (tester) async {
    final child = (await tester.runAsync(() async {
      final p = await mine('Aaa errands');
      return mine('Courier', parentId: p);
    }))!;
    await open(tester, CategoryScreen(categoryId: child));
    await tester.tap(find.byKey(Key('subcategory-$child')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('subcategory-move')));
    await settle(tester);
    expect(find.text('current'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('move-to-top')),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.byKey(const Key('move-to-top')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('move-confirm')));
    await settle(tester);
    expect((await tester.runAsync(() => row(child)))!.parentId, isNull);
    expect(find.text('Moved Courier'), findsOneWidget);
  });

  testAppWidgets('merge shows what moves, and undo puts it back', (
    tester,
  ) async {
    final (snacks, food) = (await tester.runAsync(() async {
      final s = await mine('Aaa snacks');
      final f = await mine('Aab treats');
      await db
          .into(db.budgetItems)
          .insert(
            BudgetItemsCompanion.insert(
              month: 202612,
              name: 'Snacks',
              categoryId: Value(s),
              amountMinor: 200000,
              kind: BudgetItemKind.oneOff,
            ),
          );
      return (s, f);
    }))!;
    await open(tester, CategoryScreen(categoryId: snacks));
    await tester.tap(find.byKey(const Key('category-more')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('category-merge')));
    await settle(tester);
    expect(find.text('Merge Aaa snacks'), findsOneWidget);
    expect(find.text('Budget lines moved'), findsOneWidget);
    expect(find.textContaining('1 line'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('merge-confirm')))
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(const Key('merge-into')));
    await settle(tester);
    await tester.tap(find.byKey(Key('merge-into-$food')));
    await settle(tester);
    expect(find.text('Aab treats'), findsOneWidget);
    await tester.tap(find.byKey(const Key('merge-confirm')));
    await settle(tester);
    Future<int?> budgetCategory() async =>
        (await db.select(db.budgetItems).getSingle()).categoryId;
    expect(await tester.runAsync(budgetCategory), food);
    expect((await tester.runAsync(() => row(snacks)))!.archivedAt, isNotNull);
    expect(find.text('Merged Aaa snacks'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(await tester.runAsync(budgetCategory), snacks);
    expect((await tester.runAsync(() => row(snacks)))!.archivedAt, isNull);
  });

  testAppWidgets('archive hides it; Restore brings it back', (tester) async {
    final id = (await tester.runAsync(() => mine('Aaa hobbies')))!;
    await open(tester, CategoryScreen(categoryId: id));
    await tester.tap(find.byKey(const Key('category-more')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('category-archive')));
    await settle(tester);
    expect((await tester.runAsync(() => row(id)))!.archivedAt, isNotNull);
    expect(find.text('Archived Aaa hobbies'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await open(tester, const CategoriesScreen());
    expect(find.byKey(Key('categories-$id')), findsNothing);
    await tester.scrollUntilVisible(
      find.byKey(const Key('categories-archived')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Archived · 1'), findsOneWidget);
    await tester.tap(find.text('Archived · 1'));
    await settle(tester);
    await tester.ensureVisible(find.byKey(Key('restore-$id')));
    await settle(tester);
    await tester.tap(find.byKey(Key('restore-$id')));
    await settle(tester);
    expect((await tester.runAsync(() => row(id)))!.archivedAt, isNull);
  });

  testAppWidgets('search finds a subcategory by part of its name', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final p = await mine('Aaa errands');
      await mine('Courier', parentId: p);
    });
    await open(tester, const CategoriesScreen());
    await tester.enterText(find.byKey(const Key('categories-search')), 'cour');
    await settle(tester);
    expect(find.text('Aaa errands › Courier'), findsOneWidget);
  });

  testAppWidgets('twice the text size on a small phone: nothing overflows', (
    tester,
  ) async {
    final (parent, child) = (await tester.runAsync(() async {
      final p = await mine('Aaa household errands and repairs');
      return (p, await mine('Courier and deliveries', parentId: p));
    }))!;
    tester.view
      ..physicalSize = const Size(720, 1480)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    Future<void> show(Widget home) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: home,
          ),
        ),
      );
      await settle(tester);
    }

    await show(const CategoryReorganiseScreen());
    await show(const CategoriesScreen());
    await show(CategoryScreen(categoryId: parent));
    await tester.tap(find.byKey(const Key('category-more')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('category-move')));
    await settle(tester);
    // A subcategory's id opens its parent.
    await show(CategoryScreen(categoryId: child));
    await tester.tap(find.byKey(const Key('category-more')));
    await settle(tester);
    await tester.ensureVisible(find.byKey(const Key('category-merge')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('category-merge')));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.byKey(const Key('merge-confirm')),
      300,
      scrollable: find
          .descendant(
            of: find.byType(CategoryMergeScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(tester.takeException(), isNull);
  });
}
