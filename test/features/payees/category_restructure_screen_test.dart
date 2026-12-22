// Settings › Categories: the System group and the opt-in structure, with a
// preview before anything changes. Synthetic data.
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/payees/presentation/categories_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/goals_harness.dart' show settle;
import '../../helpers/test_app.dart' show testAppWidgets;

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<Category?> byKey(String key) => (db.select(
    db.categories,
  )..where((c) => c.key.equals(key))).getSingleOrNull();

  testAppWidgets('System is collapsed; the new structure applies on confirm', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const CategoriesScreen(),
        ),
      ),
    );
    await settle(tester);
    expect(find.byKey(const Key('categories-restructure')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const Key('categories-system')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    // Collapsed: its rows are not built until opened.
    expect(find.text('Own transfer'), findsNothing);
    await tester.tap(find.text('System'));
    await settle(tester);
    expect(find.text('Own transfer'), findsOneWidget);
    // Unused, Tax computation off: hidden.
    expect(find.text('Tax'), findsNothing);

    await tester.scrollUntilVisible(
      find.byKey(const Key('categories-restructure')),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.byKey(const Key('categories-restructure')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('categories-restructure')));
    await settle(tester);
    expect(find.text('New category structure'), findsWidgets);
    expect(await tester.runAsync(() => byKey('food')), isNull);
    await tester.scrollUntilVisible(
      find.byKey(const Key('restructure-apply')),
      400,
    );
    await tester.tap(find.byKey(const Key('restructure-apply')));
    await settle(tester);
    expect(await tester.runAsync(() => byKey('food')), isNotNull);
    expect(
      (await tester.runAsync(() => byKey('friends_social')))!.archivedAt,
      isNull,
    );
  });
}
