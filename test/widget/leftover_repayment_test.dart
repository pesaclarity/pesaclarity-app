import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/forecast/cash_flow_forecast.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/debts/presentation/leftover_repayment_cards.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../helpers/test_app.dart';

/// Synthetic data: a loan repayment bill left behind by a deleted loan.
void main() {
  late AppDatabase db;
  late int bill;
  final today = CalendarDate(2026, 12, 7);
  const instalment = 5788000;

  setUp(() async {
    db = openTestDatabase();
    final category = (await (db.select(
      db.categories,
    )..where((c) => c.key.equals('loan_repayment'))).getSingle()).id;
    bill = await db
        .into(db.recurring)
        .insert(
          RecurringCompanion.insert(
            name: 'Loan Repayments',
            categoryId: Value(category),
            amountMinor: instalment,
            frequency: RecurrenceFrequency.monthly,
            startDate: CalendarDate(2026, 12, 31).startInstant,
          ),
        );
  });

  Future<List<FailingCharge>> failing() async => CashFlowForecast.project(
    balanceMinor: 100000,
    today: today,
    plan: await DriftPlanRepository(db).monthPlan(today.yearMonth),
    entries: const [],
    pace: const SpendingPace(weekdayMinor: 0, weekendMinor: 0),
  ).failingCharges;

  Future<void> pump(
    WidgetTester tester, {
    ThemeData? theme,
    double scale = 1,
    Size size = const Size(800, 1200),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        // A new scope each time, as after the app is opened again.
        key: UniqueKey(),
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 7, 9)),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.light,
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: scale,
            maxScaleFactor: scale,
            child: const Scaffold(
              body: SingleChildScrollView(child: LeftoverRepaymentCards()),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }

  final card = find.text('Loan Repayments: its loan is gone.');

  testWidgets('shows for a repayment bill whose loan is gone', (tester) async {
    await pump(tester);
    expect(card, findsOneWidget);
    expect(find.text('Remove this repayment?'), findsOneWidget);
  });

  testWidgets('Remove deletes the bill: the forecast and its warning clear', (
    tester,
  ) async {
    expect(await tester.runAsync(failing), hasLength(1));
    await pump(tester);
    await tester.tap(find.byKey(Key('leftover-repayment-remove-$bill')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(await tester.runAsync(failing), isEmpty);
  });

  testWidgets('Keep hides the card, also after a rebuild', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(Key('leftover-repayment-keep-$bill')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    await pump(tester);
    expect(card, findsNothing);
    // The bill itself stays.
    expect(
      await tester.runAsync(() => db.select(db.recurring).get()),
      hasLength(1),
    );
  });

  for (final (name, theme) in [
    ('light', AppTheme.light),
    ('dark', AppTheme.dark),
    ('light high contrast', AppTheme.lightHighContrast),
    ('dark high contrast', AppTheme.darkHighContrast),
  ]) {
    testWidgets('holds up at 2x text on a narrow phone, $name', (tester) async {
      await pump(tester, theme: theme, scale: 2, size: const Size(320, 1400));
      expect(tester.takeException(), isNull);
      expect(card, findsOneWidget);
      expect(find.text('Remove'), findsOneWidget);
      expect(find.text('Keep'), findsOneWidget);
    });
  }
}
