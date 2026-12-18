import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/goals_repository.dart';
import 'package:pesaclarity/src/domain/goals/savings_goal.dart';
import 'package:pesaclarity/src/features/goals/presentation/goal_add_sheet.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/goals_harness.dart';
import '../../helpers/test_app.dart';

int _kes(int shillings) => shillings * 100;

void main() {
  late AppDatabase db;
  late DriftGoalsRepository goals;

  setUp(() {
    db = openTestDatabase();
    goals = DriftGoalsRepository(db);
  });
  tearDown(() => db.close());

  Future<SavingsGoal> fund() async {
    final id = await goals.add(
      name: 'Emergency fund',
      targetMinor: _kes(60000),
      savedMinor: _kes(20000),
    );
    return (await goals.goals()).singleWhere((g) => g.id == id);
  }

  Future<void> open(WidgetTester tester, SavingsGoal goal) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => goalsTestNow),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showGoalAddSheet(context, goal),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await settle(tester);
  }

  testWidgets('adds to what is saved, and Undo takes it back', (tester) async {
    final goal = (await tester.runAsync(fund))!;
    await open(tester, goal);
    expect(find.text('Add to Emergency fund'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '2,500');
    await tester.tap(find.byKey(const Key('goal-add-save')));
    await settle(tester);
    expect(
      (await tester.runAsync(goals.goals))!.single.savedMinor,
      _kes(22500),
    );
    expect(find.text('Added 2,500 to Emergency fund'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(
      (await tester.runAsync(goals.goals))!.single.savedMinor,
      _kes(20000),
    );
  });

  testWidgets('asks for an amount', (tester) async {
    final goal = (await tester.runAsync(fund))!;
    await open(tester, goal);
    await tester.tap(find.byKey(const Key('goal-add-save')));
    await settle(tester);
    expect(find.text('Add to Emergency fund'), findsOneWidget);
    expect(
      (await tester.runAsync(goals.goals))!.single.savedMinor,
      _kes(20000),
    );
  });

  testWidgets('a goal kept in a savings pocket says where to put money', (
    tester,
  ) async {
    final goal = (await tester.runAsync(fund))!;
    await open(
      tester,
      SavingsGoal(
        id: goal.id,
        name: goal.name,
        targetMinor: goal.targetMinor,
        savedMinor: goal.savedMinor,
        backing: const GoalBacking(
          accountId: 1,
          accountName: 'Example Saver',
          pocketId: 1,
          pocketName: 'Rainy day',
        ),
      ),
    );
    expect(
      find.text(
        'Emergency fund follows Rainy day in Example Saver. Money you put '
        'there shows here.',
      ),
      findsOneWidget,
    );
    expect(find.byType(TextFormField), findsNothing);
  });
}
