import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/income/payday_rule.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/home/application/safe_to_spend_provider.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';
import 'package:pesaclarity/src/features/income/presentation/payday_rule_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

/// An M-Pesa account and KES 30,000 a month for food, no income.
Future<void> _seed(AppDatabase db) async {
  final food = await db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          name: 'Example food',
          type: CategoryType.expense,
          isDailySpending: const Value(true),
        ),
      );
  await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: DateTime.utc(2026),
        ),
      );
  await db
      .into(db.recurring)
      .insert(
        RecurringCompanion.insert(
          name: 'Food',
          categoryId: Value(food),
          amountMinor: 3000000,
          frequency: RecurrenceFrequency.monthly,
          startDate: DateTime.utc(2026),
        ),
      );
}

final _now = DateTime.utc(2026, 10, 20, 9);

ProviderContainer _container(AppDatabase db) {
  final c = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => _now),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  test('a payday rule sets the pay cycle safe to spend runs over', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    await _seed(db);
    final c = _container(db)..listen(safeToSpendTodayProvider, (_, _) {});

    // No income in the messages: the calendar month.
    expect(await c.read(paydayProvider.future), isNull);
    final month = (await c.read(safeToSpendTodayProvider.future))!;
    expect(month.payCycle, isFalse);

    await c
        .read(paydayRuleProvider.notifier)
        .use(const MonthlyDate(25, weekend: WeekendMove.stay));
    final payday = (await c.read(paydayProvider.future))!;
    expect(payday.last, CalendarDate(2026, 9, 25));
    expect(
      payday.nextAfter(CalendarDate(2026, 10, 20)),
      CalendarDate(2026, 10, 25),
    );
    final cycle = (await c.read(safeToSpendTodayProvider.future))!;
    expect(cycle.payCycle, isTrue);
    expect(cycle.periodFirst, CalendarDate(2026, 9, 25));
    expect(cycle.periodLast, CalendarDate(2026, 10, 24));
    // A month's pay cycle keeps the whole month's budget.
    expect(cycle.budgetMinor, 3000000);

    // Saved with the space, and back to messages on request.
    final fresh = _container(db);
    expect(
      (await fresh.read(paydayRuleProvider.future))!.toJson(),
      const MonthlyDate(25, weekend: WeekendMove.stay).toJson(),
    );
    await fresh.read(paydayRuleProvider.notifier).use(null);
    expect(await fresh.read(paydayProvider.future), isNull);
  });

  testWidgets('choosing a rule saves it and shows the next paydays', (
    tester,
  ) async {
    final db = openTestDatabase();
    addTearDown(db.close);
    await tester.runAsync(() => _seed(db));
    tester.view
      ..physicalSize = const Size(400, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = _container(db);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const PaydayRuleScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No steady pay found yet'), findsOneWidget);
    expect(find.text('NEXT PAYDAYS'), findsNothing);

    await tester.tap(find.byKey(const Key('payday-window')));
    await tester.pumpAndSettle();
    final rule = c.read(paydayRuleProvider).value;
    expect(rule, isA<PayWindow>());
    expect(find.textContaining('plans run to the 5th'), findsOneWidget);
    expect(find.text('NEXT PAYDAYS'), findsOneWidget);
    expect(find.text('Thu 5 Nov'), findsOneWidget);

    await tester.tap(find.byKey(const Key('payday-date')));
    await tester.pumpAndSettle();
    expect(c.read(paydayRuleProvider).value!.toJson(), {
      'kind': 'date',
      'day': 28,
      'weekend': 'before',
    });
    // 28 Nov 2026 is a Saturday.
    expect(find.text('Fri 27 Nov'), findsOneWidget);
    expect(
      find.textContaining('28 Nov is a Saturday, so it is the Friday before.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('payday-messages')));
    await tester.pumpAndSettle();
    expect(c.read(paydayRuleProvider).value, isNull);
  });

  test('the Settings line names the rule, or the messages', () {
    expect(paydaySummary(null, null), 'From your messages');
    expect(
      paydaySummary(const PayWindow(29, 5), null),
      'Between the 29th and the 5th',
    );
  });
}
