import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/goals_repository.dart';
import 'package:pesaclarity/src/domain/goals/savings_goal.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/goals/presentation/goal_add_sheet.dart';
import 'package:pesaclarity/src/features/goals/presentation/goal_sheet.dart';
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

  Future<void> open(
    WidgetTester tester,
    SavingsGoal goal, {
    Future<void> Function(BuildContext, SavingsGoal) sheet = showGoalAddSheet,
  }) async {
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
                onPressed: () => sheet(context, goal),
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

  testWidgets('withdraws no more than is saved, and Undo puts it back', (
    tester,
  ) async {
    final goal = (await tester.runAsync(fund))!;
    await open(tester, goal, sheet: showGoalWithdrawSheet);
    expect(find.text('Withdraw from Emergency fund'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), '25,000');
    await tester.tap(find.byKey(const Key('goal-add-save')));
    await settle(tester);
    expect(find.text('Only 20,000 saved.'), findsOneWidget);
    expect(
      (await tester.runAsync(goals.goals))!.single.savedMinor,
      _kes(20000),
    );

    await tester.enterText(find.byType(TextFormField), '5,000');
    await tester.tap(find.byKey(const Key('goal-add-save')));
    await settle(tester);
    expect(
      (await tester.runAsync(goals.goals))!.single.savedMinor,
      _kes(15000),
    );
    expect(find.text('Withdrew 5,000 from Emergency fund'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(
      (await tester.runAsync(goals.goals))!.single.savedMinor,
      _kes(20000),
    );
  });

  testWidgets('the goal sheet closes, then opens Add money or Withdraw', (
    tester,
  ) async {
    final goal = (await tester.runAsync(fund))!;
    Future<void> edit(BuildContext c, SavingsGoal g) =>
        showGoalSheet(c, today: CalendarDate.local(goalsTestNow), goal: g);
    await open(tester, goal, sheet: edit);
    expect(find.text('Edit Emergency fund'), findsOneWidget);

    await tester.tap(find.byKey(const Key('goal-sheet-withdraw')));
    await settle(tester);
    expect(find.text('Edit Emergency fund'), findsNothing);
    expect(find.text('Withdraw from Emergency fund'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await settle(tester);

    await tester.tap(find.text('Open'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('goal-sheet-add')));
    await settle(tester);
    expect(find.text('Edit Emergency fund'), findsNothing);
    expect(find.text('Add to Emergency fund'), findsOneWidget);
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
