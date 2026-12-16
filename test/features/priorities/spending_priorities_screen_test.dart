// Settings › Spending priorities: nothing set by default; a choice is
// stored as a rule from today unless "Apply to past spending" is on.
// Synthetic data.
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/priorities_repository.dart';
import 'package:pesaclarity/src/domain/priorities/spending_priorities.dart';
import 'package:pesaclarity/src/features/priorities/presentation/spending_priorities_screen.dart';
import 'package:pesaclarity/src/shared/widgets/choice_menu.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/goals_harness.dart' show settle;

/// 16 December 2026, 08:00 EAT.
final _now = DateTime.utc(2026, 12, 16, 5);

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const SpendingPrioritiesScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('a choice applies from today and never by default', (
    tester,
  ) async {
    await pump(tester);
    expect(await PrioritiesRepository(db).all(), isEmpty);
    expect(find.text('Unclassified'), findsWidgets);

    await tester.tap(find.byType(ChoiceMenu<SpendingPriority?>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Basic needs').last);
    await settle(tester);

    final rules = await PrioritiesRepository(db).all();
    expect(rules, hasLength(1));
    expect(rules.single.priority, SpendingPriority.basic);
    expect(rules.single.effectiveFrom, isNotNull);
  });

  testWidgets('Apply to past spending stores a rule with no start', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('priorities-past')));
    await settle(tester);
    await tester.tap(find.byType(ChoiceMenu<SpendingPriority?>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Luxuries').last);
    await settle(tester);

    final rules = await PrioritiesRepository(db).all();
    expect(rules.single.priority, SpendingPriority.luxury);
    expect(rules.single.effectiveFrom, isNull);
  });
}
