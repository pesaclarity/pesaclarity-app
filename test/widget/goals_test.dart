import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/goals_repository.dart';
import 'package:pesaclarity/src/domain/debts/debt.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/shared/widgets/hero_figure_card.dart';

import '../helpers/goals_harness.dart';
import '../helpers/test_app.dart';

void main() {
  Future<void> seed(AppDatabase db) async {
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingBalanceMinor: const Value(5000000),
            openingDate: DateTime.utc(2026, 9),
          ),
        );
    final debts = DriftDebtsRepository(db);
    final bank = await debts.add(
      DebtsCompanion.insert(
        lender: 'Bank salary advance',
        type: DebtType.salaryAdvance,
        startingBalanceMinor: 10000000,
        annualRateBasisPoints: const Value(1300),
        minimumPaymentMinor: const Value(2000000),
      ),
    );
    await debts.confirmBalance(bank, 8230000, DateTime.utc(2026, 10));
    final family = await debts.add(
      DebtsCompanion.insert(
        lender: 'Family loan',
        type: DebtType.family,
        startingBalanceMinor: 2100000,
        isFormal: const Value(false),
      ),
    );
    await debts.setInstalments(family, [
      DebtInstalment(dueDate: CalendarDate(2027, 1, 31), amountMinor: 2100000),
    ]);
    final goals = DriftGoalsRepository(db);
    await goals.add(
      name: 'Emergency fund',
      targetMinor: 15000000,
      savedMinor: 6000000,
      targetDate: CalendarDate(2026, 12, 31),
    );
    await goals.add(name: 'New laptop', targetMinor: 30000000);
  }

  testAppWidgets('shows debt progress, goals and net worth', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seed(db));
    await pumpGoals(tester, db: db);

    // Ledger: debts are one line on Goals; each debt is on Debts.
    await tester.scrollUntilVisible(find.byKey(const Key('goals-debts')), 200);
    expect(find.textContaining('2 · '), findsOneWidget);
    expect(find.text('103,300'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('New laptop'), 200);
    expect(find.text('60,000 of 150,000'), findsOneWidget);
    expect(find.text('30,000 a month to Dec 2026'), findsOneWidget);
    expect(find.text('0 of 300,000'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Net worth'), 200);
    // 50,000 in M-Pesa less 82,300 and 21,000 owed.
    expect(find.text('-53,300'), findsOneWidget);
    expect(find.text('You owe 21,000'), findsOneWidget);
  });

  testAppWidgets('Lending sits under the goals, above net worth', (
    tester,
  ) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seed(db));
    await pumpGoals(tester, db: db);

    final lending = find.byKey(const Key('goals-lending'));
    await tester.scrollUntilVisible(find.text('Net worth'), 200);
    expect(lending, findsOneWidget);
    expect(
      find.descendant(of: lending, matching: find.text('Lending')),
      findsOneWidget,
    );
    double top(Finder f) => tester.getTopLeft(f).dy;
    expect(top(find.text('New laptop')), lessThan(top(lending)));
    expect(top(lending), lessThan(top(find.text('Net worth'))));
  });

  testAppWidgets('with no goals, Lending still comes before net '
      'worth', (tester) async {
    final db = openTestDatabase();
    await pumpGoals(tester, db: db);
    final lending = find.byKey(const Key('goals-lending'));
    await tester.scrollUntilVisible(find.text('Net worth'), 200);
    expect(
      find.descendant(of: lending, matching: find.text('Money others owe you')),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(lending).dy,
      lessThan(tester.getTopLeft(find.text('Net worth')).dy),
    );
  });

  testAppWidgets('adds, edits and deletes a goal', (tester) async {
    final db = openTestDatabase();
    await pumpGoals(tester, db: db);

    expect(
      find.text(
        // No Fuliza message yet, so Fuliza is not among the examples.
        'Loans, cards and family loans',
      ),
      findsOneWidget,
    );
    expect(find.text('Add a debt'), findsNothing);
    expect(find.text('Debt-free'), findsNothing);
    await tester.tap(find.byTooltip('Add a goal'));
    await settle(tester);
    await tester.enterText(
      fieldLabelled('What are you saving for?', type: TextFormField),
      'School fees',
    );
    await tester.enterText(
      fieldLabelled('Target', type: TextFormField),
      '45,000',
    );
    await tester.enterText(
      fieldLabelled('Saved so far', type: TextFormField),
      '15000',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);

    expect(find.text('School fees'), findsOneWidget);
    expect(find.text('15,000 of 45,000'), findsOneWidget);

    await tester.tap(find.text('School fees'));
    await settle(tester);
    await tester.enterText(
      fieldLabelled('Saved so far', type: TextFormField),
      '45,000',
    );
    // Under Add money and Withdraw: scrolled into view first.
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(find.text('Reached'), findsOneWidget);

    await tester.tap(find.text('School fees'));
    await settle(tester);
    // Below the Keep it aside switch: scrolled into view first.
    await tester.ensureVisible(find.text('Delete goal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete goal'));
    await settle(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await settle(tester);
    expect(find.text('School fees'), findsNothing);
    expect(
      await tester.runAsync(() => DriftGoalsRepository(db).goals()),
      isEmpty,
    );
  });

  testAppWidgets('a goal needs a name and a target', (tester) async {
    await pumpGoals(tester, db: openTestDatabase());
    await tester.tap(find.byTooltip('Add a goal'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await settle(tester);
    expect(find.text('Enter a name, such as School fees.'), findsOneWidget);
    expect(find.text('Enter an amount above 0.'), findsOneWidget);
  });

  testAppWidgets('with nothing yet, Goals leads with Saving for', (
    tester,
  ) async {
    await pumpGoals(tester, db: openTestDatabase());

    // Ledger: the goals lead, under the title; no lead card.
    expect(find.byType(HeroFigureCard), findsNothing);
    // The title's New goal, and the empty state's one action.
    expect(find.text('New goal'), findsNWidgets(2));
    expect(find.text('Add a debt'), findsNothing);
    expect(find.text('Loans, cards and family loans'), findsOneWidget);
    expect(find.text('No goals yet'), findsOneWidget);
    expect(find.byKey(const Key('goals-empty-new')), findsOneWidget);
  });

  testAppWidgets('debts open the Debts screen', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seed(db));
    await pumpGoals(tester, db: db);
    await tester.tap(find.byKey(const Key('goals-debts')));
    await settle(tester);
    expect(find.text('Debts screen'), findsOneWidget);
  });
}
