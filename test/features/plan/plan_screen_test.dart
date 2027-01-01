import 'dart:math' as math;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/ledger/activity_feed.dart';
import 'package:pesaclarity/src/domain/plan/plan_groups.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/ledger/application/ledger_jobs.dart';
import 'package:pesaclarity/src/features/plan/presentation/bills_calendar_view.dart';
import 'package:pesaclarity/src/features/plan/presentation/payday_screen.dart';
import 'package:pesaclarity/src/features/plan/presentation/plan_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

/// Thursday 26 November 2026, 09:00 EAT.
final now = DateTime.utc(2026, 11, 26, 6);

/// Machado, Oliveira and Fernandes (2009) at full severity, on linear RGB.
const protanopia = [
  [0.152286, 1.052583, -0.204868],
  [0.114503, 0.786281, 0.099216],
  [-0.003882, -0.048116, 1.051998],
];
const deuteranopia = [
  [0.367322, 0.860646, -0.227968],
  [0.280085, 0.672501, 0.047413],
  [-0.011820, 0.042940, 0.968881],
];

double _linear(double v) =>
    v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

/// [colour] as someone with [deficiency] sees it, in CIELAB.
List<double> simulatedLab(Color colour, List<List<double>> deficiency) {
  final rgb = [colour.r, colour.g, colour.b].map(_linear).toList();
  final s = [
    for (final row in deficiency)
      (row[0] * rgb[0] + row[1] * rgb[1] + row[2] * rgb[2]).clamp(0.0, 1.0),
  ];
  final x = (0.4124 * s[0] + 0.3576 * s[1] + 0.1805 * s[2]) / 0.95047;
  final y = 0.2126 * s[0] + 0.7152 * s[1] + 0.0722 * s[2];
  final z = (0.0193 * s[0] + 0.1192 * s[1] + 0.9505 * s[2]) / 1.08883;
  double f(double t) =>
      t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;
  return [116 * f(y) - 16, 500 * (f(x) - f(y)), 200 * (f(y) - f(z))];
}

/// The CIE76 colour difference between two CIELAB colours.
double labDistance(List<double> a, List<double> b) => math.sqrt(
  [for (var i = 0; i < 3; i++) (a[i] - b[i]) * (a[i] - b[i])]
      .reduce((p, q) => p + q),
);

Future<int> categoryId(AppDatabase db, String key) async => (await (db.select(
  db.categories,
)..where((c) => c.key.equals(key))).getSingle()).id;

Future<void> addBill(
  AppDatabase db,
  String name,
  String key,
  int shillings, {
  required DateTime start,
}) async => db
    .into(db.recurring)
    .insert(
      RecurringCompanion.insert(
        name: name,
        categoryId: Value(await categoryId(db, key)),
        amountMinor: shillings * 100,
        frequency: RecurrenceFrequency.monthly,
        startDate: start,
      ),
    );

Future<void> spend(
  AppDatabase db,
  int account,
  String key,
  int shillings,
  DateTime at,
) async => db
    .into(db.transactions)
    .insert(
      TransactionsCompanion.insert(
        accountId: account,
        occurredAt: at,
        amountMinor: shillings * 100,
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.till),
        categoryOverrideId: Value(await categoryId(db, key)),
        source: TransactionSource.sms,
      ),
    );

Future<void> seedNovember(AppDatabase db, {DateTime? start}) async {
  final from = start ?? DateTime.utc(2026, 11);
  await addBill(
    db,
    'Salary',
    'salary',
    181600,
    start: DateTime.utc(2026, 11, 25),
  );
  await addBill(
    db,
    'Rent',
    'rent',
    15000,
    start: from.add(const Duration(days: 4)),
  );
  await addBill(db, 'Eating out', 'eating_out', 5000, start: from);
  await addBill(db, 'Transport', 'transport', 12000, start: from);
  final account = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: DateTime.utc(2026),
        ),
      );
  await spend(db, account, 'rent', 15000, DateTime.utc(2026, 11, 5, 9));
  await spend(db, account, 'eating_out', 6420, DateTime.utc(2026, 11, 10, 9));
  await spend(db, account, 'transport', 6960, DateTime.utc(2026, 11, 12, 9));
}

/// Lets the plan reload from the database after a change.
Future<void> _reload(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> pumpScreen(
  WidgetTester tester,
  AppDatabase db,
  Widget screen, {
  void Function(Uri opened)? onActivity,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
      child: onActivity == null
          ? MaterialApp(theme: AppTheme.light, home: screen)
          : MaterialApp.router(
              theme: AppTheme.light,
              routerConfig: GoRouter(
                routes: [
                  GoRoute(path: '/', builder: (_, _) => screen),
                  GoRoute(
                    path: '/activity',
                    builder: (_, s) {
                      onActivity(s.uri);
                      return const SizedBox();
                    },
                  ),
                ],
              ),
            ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testAppWidgets('no budgets yet: one starter adds a monthly budget', (
    tester,
  ) async {
    final db = openTestDatabase();
    await pumpScreen(tester, db, const PlanScreen());
    expect(find.text('No budgets yet'), findsOneWidget);
    expect(find.byKey(const Key('plan-empty-new')), findsOneWidget);
    expect(find.text('Food · 12,000'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('plan-starter-groceries')));
    await tester.tap(find.byKey(const Key('plan-starter-groceries')));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Food budget added'), findsOneWidget);
    expect(find.text('No budgets yet'), findsNothing);
    final bill = (await tester.runAsync(
      () => db.select(db.recurring).getSingle(),
    ))!;
    expect(bill.name, 'Food');
    expect(bill.amountMinor, 1200000);
    expect(
      bill.categoryId,
      await tester.runAsync(() => categoryId(db, 'groceries')),
    );
  });

  testAppWidgets('shows the plan against income, by category', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedNovember(db));
    await pumpScreen(tester, db, const PlanScreen());

    expect(find.text('Nov 2026'), findsOneWidget);
    expect(find.text('32,000 planned'), findsOneWidget);
    expect(find.text('of 181,600 income · 149,600 free'), findsOneWidget);
    expect(find.text('Living 32,000'), findsOneWidget);

    // Only going over is said in words; the bar shows the rest.
    expect(find.text('Over by 1,420'), findsOneWidget);
    expect(find.text('In progress'), findsNothing);
    expect(find.text('Done'), findsNothing);
    expect(find.text('15,000 of 15,000'), findsOneWidget);
    expect(find.text('6,420 of 5,000'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Surplus 149,600'), 200);
    expect(find.text('Surplus 149,600'), findsOneWidget);
    expect(find.text('All to savings'), findsOneWidget);

    // Salary was due yesterday, so payday autopilot is on offer. (Found
    // off screen too: the estimate line moves the list down a little.)
    expect(
      find.text('Payday: split 181,600', skipOffstage: false),
      findsOneWidget,
    );

    // The list runs on past the bills (Subscriptions), so scroll back.
    await tester.scrollUntilVisible(
      find.text('Pending only'),
      -200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last,
    );
    await tester.tap(find.text('Pending only'));
    await tester.pumpAndSettle();
    expect(find.text('15,000 of 15,000'), findsNothing);
    expect(find.text('Show all'), findsOneWidget);
  });

  testAppWidgets('draws the income bar at its full height', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedNovember(db));
    await pumpScreen(tester, db, const PlanScreen());

    final bar = find.byWidgetPredicate(
      (w) => w is SizedBox && w.height == 10 && w.child is Row,
    );
    final segments = find.descendant(
      of: bar,
      matching: find.byType(ColoredBox),
    );
    expect(segments, findsWidgets);
    for (var i = 0; i < segments.evaluate().length; i++) {
      expect(tester.getSize(segments.at(i)).height, 10);
    }
  });

  for (final (name, theme) in [
    ('light', AppTheme.light),
    ('dark', AppTheme.dark),
  ]) {
    testWidgets('gives every plan group its own colour in $name', (
      tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      final colours = {
        for (final g in PlanGroup.values) planGroupColour(context, g),
      };
      expect(colours, hasLength(PlanGroup.values.length));
      // Only one may be a neutral grey: two greys read as one group.
      final greys = colours.where((c) => HSLColor.fromColor(c).saturation == 0);
      expect(greys, hasLength(lessThanOrEqualTo(1)));
      // And they stay apart with red-green colour blindness.
      for (final deficiency in [protanopia, deuteranopia]) {
        final seen = colours.map((c) => simulatedLab(c, deficiency)).toList();
        for (var i = 0; i < seen.length; i++) {
          for (var j = i + 1; j < seen.length; j++) {
            expect(
              labDistance(seen[i], seen[j]),
              greaterThan(12),
              reason: '${colours.elementAt(i)} and ${colours.elementAt(j)}',
            );
          }
        }
      }
    });
  }

  testAppWidgets('adds a one-off to the month', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedNovember(db));
    await pumpScreen(tester, db, const PlanScreen());

    final add = find.byTooltip('Add to Nov 2026');
    await scrollTo(tester, add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.text('One-off'));
    await tester.pumpAndSettle();
    await tester.enterText(fieldLabelled('Name', type: TextFormField), 'Gift');
    await tester.enterText(
      fieldLabelled('Amount', type: TextFormField),
      '2,500',
    );
    await tapText(tester, 'Save');
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    expect(find.text('Gift'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('34,500 planned'),
      -200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('34,500 planned'), findsOneWidget);
  });

  testAppWidgets('closes finished months and carries unpaid bills', (
    tester,
  ) async {
    final db = openTestDatabase();
    await tester.runAsync(() async {
      await seedNovember(db, start: DateTime.utc(2026, 10));
      // The ledger jobs close finished months as the app opens; reading
      // Plan does not (DB-17).
      final app = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
      );
      await app.read(ledgerJobsProvider).run();
      await app.read(ledgerJobsProvider).stop();
      app.dispose();
    });
    await pumpScreen(tester, db, const PlanScreen());

    // October's rent was never paid, so it is carried into November.
    await scrollTo(tester, find.textContaining('Carried forward'));
    expect(find.textContaining('Carried forward'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('15,000 of 30,000'),
      -200,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .last,
    );
    expect(find.text('15,000 of 30,000'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byTooltip('Previous month'),
      -200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.ensureVisible(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text('Oct 2026'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('This month is closed'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.textContaining('This month is closed'), findsOneWidget);
  });

  testAppWidgets('payday checklist ticks off each task', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedNovember(db));
    await pumpScreen(tester, db, const PaydayScreen());

    expect(find.text('KES 181,600'), findsOneWidget);
    expect(find.text('Set aside'), findsOneWidget);
    expect(find.text('Day-to-day spending'), findsOneWidget);
    expect(find.text('Surplus to savings'), findsOneWidget);
    expect(find.textContaining('0 of 2 done'), findsOneWidget);

    await tester.tap(find.text('Day-to-day spending'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 of 2 done'), findsOneWidget);
  });

  testAppWidgets('marks a bill paid without a transaction, then undoes it '
      '(mockup 17)', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() async {
      await addBill(db, 'Rent', 'rent', 32000, start: DateTime.utc(2026, 11));
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'M-Pesa',
              type: AccountType.mpesa,
              openingDate: DateTime.utc(2026),
            ),
          );
    });
    await pumpScreen(tester, db, const PlanScreen());
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    final mark = find.text('Mark paid');
    await tester.scrollUntilVisible(mark, 200);
    await tester.pumpAndSettle();
    await tester.tap(mark);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('mark-paid-proof')),
      'TLA4XZ91QK Confirmed. Ksh32,000.00 sent to EXAMPLE LANDLORD on '
      '1/11/26 at 9:15 AM.',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('mark-paid-save')));
    await tester.tap(find.byKey(const Key('mark-paid-save')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    final rows = (await tester.runAsync(
      () => db.select(db.planPayments).get(),
    ))!;
    expect(rows.single.amountMinor, 3200000);
    expect(rows.single.reference, 'TLA4XZ91QK');
    expect(rows.single.accountId, isNull);
    expect(find.text('Manual, waiting for a message'), findsOneWidget);
    expect(
      find.textContaining('marked by you · proof attached'),
      findsOneWidget,
    );
    // Nothing was added to any account.
    expect(
      (await tester.runAsync(() => db.select(db.transactions).get()))!,
      isEmpty,
    );

    final undo = find.byKey(Key('marked-undo-${rows.single.id}'));
    await tester.scrollUntilVisible(undo, 200);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.tap(undo);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    final after = (await tester.runAsync(
      () => db.select(db.planPayments).get(),
    ))!;
    expect(after.single.undoneAt, isNotNull);
    expect(find.text('Mark paid'), findsOneWidget);
  });

  testAppWidgets('a bill from the calendar or Home can be marked paid', (
    tester,
  ) async {
    final db = openTestDatabase();
    await tester.runAsync(
      () => addBill(db, 'Rent', 'rent', 32000, start: DateTime.utc(2026, 11)),
    );
    await pumpScreen(
      tester,
      db,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => openPlanBill(
              context,
              name: 'Rent',
              due: CalendarDate(2026, 11, 1),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('Due Sun 1 Nov · from Plan'), findsOneWidget);

    await tester.tap(find.text('Mark paid'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('mark-paid-save')));
    await tester.tap(find.byKey(const Key('mark-paid-save')));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();

    final rows = (await tester.runAsync(
      () => db.select(db.planPayments).get(),
    ))!;
    expect(rows.single.amountMinor, 3200000);
    // The bill's sheet now shows what was marked, with Undo.
    expect(find.text('Mark paid'), findsNothing);
    expect(find.byKey(Key('marked-undo-${rows.single.id}')), findsOneWidget);
    expect(find.text('Edit'), findsOneWidget);
  });

  testAppWidgets('a budget opens in place: why, lines, where it went', (
    tester,
  ) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedNovember(db));
    await pumpScreen(tester, db, const PlanScreen());

    // Rent is paid; what is left of the month's bills is still due.
    expect(find.textContaining('bills due'), findsNothing);
    expect(find.text('Paid'), findsOneWidget);

    final eating = find.text('Eating out').first;
    await tester.ensureVisible(eating);
    await tester.tap(eating);
    await tester.pumpAndSettle();
    expect(find.text('WHY'), findsOneWidget);
    expect(find.text('LINES'), findsOneWidget);
    expect(find.text('WHERE IT WENT'), findsOneWidget);
    expect(find.text('All 1'), findsOneWidget);
    expect(find.text('1×'), findsOneWidget);
    expect(find.text('Add item'), findsOneWidget);

    // One open at a time.
    await tester.tap(find.text('Transport').first);
    await tester.pumpAndSettle();
    expect(find.text('WHY'), findsNothing);
    expect(find.text('Warn me at'), findsOneWidget);
  });

  testAppWidgets('a payee in a budget opens exactly its transactions', (
    tester,
  ) async {
    final db = openTestDatabase();
    late int eatingOut;
    await tester.runAsync(() async {
      await seedNovember(db);
      eatingOut = await categoryId(db, 'eating_out');
      final account = (await db.select(db.accounts).get()).first.id;
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: account,
              occurredAt: DateTime.utc(2026, 11, 11, 9),
              amountMinor: 120000,
              direction: TransactionDirection.outflow,
              kind: const Value(TransactionKind.till),
              categoryOverrideId: Value(eatingOut),
              counterpartyName: const Value('Java House'),
              source: TransactionSource.sms,
            ),
          );
    });
    Uri? opened;
    await pumpScreen(
      tester,
      db,
      const PlanScreen(),
      onActivity: (uri) => opened = uri,
    );
    final eating = find.text('Eating out').first;
    await tester.ensureVisible(eating);
    await tester.tap(eating);
    await tester.pumpAndSettle();

    final payee = find.text('Java House');
    await tester.ensureVisible(payee);
    await tester.tap(payee);
    await tester.pumpAndSettle();
    final filter = ActivityFilter.fromQuery(opened!.queryParameters);
    expect(filter.payee, 'Java House');
    expect(filter.categoryId, eatingOut);
    expect(filter.from, CalendarDate(2026, 11, 1));
    expect(filter.to, CalendarDate(2026, 11, 30));
  });

  testAppWidgets('spending with no plan line folds under Not in a budget', (
    tester,
  ) async {
    final db = openTestDatabase();
    await tester.runAsync(() async {
      await seedNovember(db);
      final account = (await db.select(db.accounts).get()).first.id;
      await spend(
        db,
        account,
        'airtime_data',
        800,
        DateTime.utc(2026, 11, 14, 9),
      );
    });
    await pumpScreen(tester, db, const PlanScreen());

    final group = find.byKey(const Key('plan-not-in-budget'));
    await tester.ensureVisible(group);
    expect(find.text('1 category'), findsOneWidget);
    await tester.tap(group);
    await tester.pumpAndSettle();

    final row = find.byKey(
      Key(
        'plan-unplanned-${await tester.runAsync(() => categoryId(db, 'airtime_data'))}',
      ),
    );
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('See transactions'), findsOneWidget);
    await tester.tap(find.text('Make a budget'));
    await tester.pumpAndSettle();
    // A monthly budget for it starts at a round 1,000.
    expect(find.text('1,000'), findsOneWidget);
  });

  testAppWidgets('an over budget is covered from another for this month', (
    tester,
  ) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedNovember(db));
    await pumpScreen(tester, db, const PlanScreen());
    final eatingOut = await tester.runAsync(() => categoryId(db, 'eating_out'));

    final eating = find.text('Eating out').first;
    await tester.ensureVisible(eating);
    await tester.tap(eating);
    await tester.pumpAndSettle();
    // Eating out is 1,420 over; Transport has 5,040 left.
    final cover = find.byKey(Key('plan-cover-$eatingOut'));
    await tester.ensureVisible(cover);
    expect(find.text('Move 1,420 from Transport'), findsOneWidget);
    await tester.tap(cover);
    await _reload(tester);

    expect(find.text('Moved 1,420 from Transport'), findsOneWidget);
    expect(find.textContaining('of 6,420', findRichText: true), findsOneWidget);
    expect(
      find.textContaining('of 10,580', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('Over by'), findsNothing);
    expect(find.text('From Transport'), findsOneWidget);

    // Undo in the open budget puts both back.
    final moved = (await tester.runAsync(
      () => db.select(db.budgetMoves).getSingle(),
    ))!;
    final undo = find.byKey(Key('plan-undo-move-${moved.id}'));
    await Scrollable.ensureVisible(tester.element(undo), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(undo);
    await _reload(tester);
    expect(find.textContaining('of 5,000', findRichText: true), findsOneWidget);
    expect(
      find.textContaining('of 12,000', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Over by 1,420'), findsOneWidget);
    expect(find.text('From Transport'), findsNothing);
  });

  testAppWidgets('Move money takes a chosen amount, and the note undoes it', (
    tester,
  ) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedNovember(db));
    await pumpScreen(tester, db, const PlanScreen());
    final eatingOut = await tester.runAsync(() => categoryId(db, 'eating_out'));
    final transport = await tester.runAsync(() => categoryId(db, 'transport'));

    // Transport has money left but nothing to take it from.
    final transportRow = find.byKey(Key('plan-category-$transport'));
    await tester.ensureVisible(transportRow);
    await tester.tap(transportRow);
    await tester.pumpAndSettle();
    final adjustTransport = find.byKey(Key('plan-adjust-$transport'));
    await tester.ensureVisible(adjustTransport);
    await tester.tap(adjustTransport);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move from another'));
    await tester.pumpAndSettle();
    expect(find.text('No other budget has money left.'), findsOneWidget);
    Navigator.of(tester.element(find.text('No other budget has money left.')))
        .pop();
    await tester.pumpAndSettle();

    final eating = find.byKey(Key('plan-category-$eatingOut'));
    await tester.scrollUntilVisible(
      eating,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(tester.element(eating), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(eating);
    await tester.pumpAndSettle();
    // Adjust, then Move from another (it was a Move money chip).
    final move = find.byKey(Key('plan-adjust-$eatingOut'));
    await tester.ensureVisible(move);
    await tester.tap(move);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move from another'));
    await tester.pumpAndSettle();

    expect(find.text('Move to Eating out'), findsOneWidget);
    expect(find.text('Transport · 5,040 left'), findsOneWidget);
    final amount = find.descendant(
      of: find.byKey(const Key('plan-move-amount')),
      matching: find.byType(TextFormField),
    );
    // More than Transport has left is refused.
    await tester.enterText(amount, '6000');
    await tester.tap(find.byKey(const Key('plan-move-save')));
    await tester.pumpAndSettle();
    expect(find.text('Up to KES 5,040.'), findsOneWidget);

    await tester.enterText(amount, '500');
    await tester.tap(find.byKey(const Key('plan-move-save')));
    await _reload(tester);
    expect(find.text('Move to Eating out'), findsNothing);
    expect(find.textContaining('of 5,500', findRichText: true), findsOneWidget);
    expect(
      find.textContaining('of 11,500', findRichText: true),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
    await _reload(tester);
    expect(find.textContaining('of 5,000', findRichText: true), findsOneWidget);
    expect(
      find.textContaining('of 12,000', findRichText: true),
      findsOneWidget,
    );
  });

  testAppWidgets('Raise the limit changes this month only, and back', (
    tester,
  ) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedNovember(db));
    await pumpScreen(tester, db, const PlanScreen());
    final eatingOut = await tester.runAsync(() => categoryId(db, 'eating_out'));

    final eating = find.byKey(Key('plan-category-$eatingOut'));
    await tester.ensureVisible(eating);
    await tester.tap(eating);
    await tester.pumpAndSettle();
    // Eating out is 1,420 over: raising starts at what was spent.
    final raise = find.byKey(Key('plan-raise-$eatingOut'));
    await Scrollable.ensureVisible(tester.element(raise), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(raise);
    await tester.pumpAndSettle();
    expect(find.text('Change the total'), findsOneWidget);
    final total = find.descendant(
      of: find.byKey(const Key('plan-adjust-total')),
      matching: find.byType(TextFormField),
    );
    expect(tester.widget<TextFormField>(total).controller!.text, '6420');
    await tester.tap(find.byKey(const Key('plan-adjust-save')));
    await _reload(tester);

    expect(find.textContaining('of 6,420', findRichText: true), findsOneWidget);
    expect(find.textContaining('Over by'), findsNothing);
    var items = (await tester.runAsync(() => db.select(db.budgetItems).get()))!;
    expect(items.single.name, 'Extra this month');
    expect(items.single.amountMinor, 142000);
    expect(items.single.month, 202611);
    // The repeating budget is not changed, so December is not either.
    final recurring = (await tester.runAsync(
      () => (db.select(
        db.recurring,
      )..where((r) => r.categoryId.equals(eatingOut!))).getSingle(),
    ))!;
    expect(recurring.amountMinor, 500000);

    // Lowering takes from the extra line first; under it, edit the lines.
    final adjust = find.byKey(Key('plan-adjust-$eatingOut'));
    await Scrollable.ensureVisible(tester.element(adjust), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(adjust);
    await tester.pumpAndSettle();
    await tester.enterText(total, '4000');
    await tester.tap(find.byKey(const Key('plan-adjust-save')));
    await tester.pumpAndSettle();
    expect(find.text('Under 5,000, edit its lines.'), findsOneWidget);
    await tester.enterText(total, '5000');
    await tester.tap(find.byKey(const Key('plan-adjust-save')));
    await _reload(tester);
    expect(find.textContaining('of 5,000', findRichText: true), findsOneWidget);
    items = (await tester.runAsync(() => db.select(db.budgetItems).get()))!;
    expect(items, isEmpty);
  });

  testAppWidgets('Leave it keeps the overspend and stops offering to cover', (
    tester,
  ) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedNovember(db));
    await pumpScreen(tester, db, const PlanScreen());
    final eatingOut = await tester.runAsync(() => categoryId(db, 'eating_out'));

    final eating = find.byKey(Key('plan-category-$eatingOut'));
    await tester.ensureVisible(eating);
    await tester.tap(eating);
    await tester.pumpAndSettle();
    final leave = find.byKey(Key('plan-leave-$eatingOut'));
    await Scrollable.ensureVisible(tester.element(leave), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(leave);
    await _reload(tester);

    expect(find.text('Left as is'), findsOneWidget);
    expect(find.text('Over by 1,420'), findsOneWidget);
    expect(find.byKey(Key('plan-cover-$eatingOut')), findsNothing);
    expect(find.byKey(Key('plan-raise-$eatingOut')), findsNothing);
    expect(find.byKey(Key('plan-leave-$eatingOut')), findsNothing);
    expect(find.byKey(Key('plan-adjust-$eatingOut')), findsOneWidget);
    final kept = (await tester.runAsync(
      () => DriftPlanRepository(db).leftOver(YearMonth(2026, 11)),
    ))!;
    expect(kept, {eatingOut});
    expect(
      (await tester.runAsync(
        () => DriftPlanRepository(db).leftOver(YearMonth(2026, 12)),
      ))!,
      isEmpty,
    );

    await tester.tap(find.widgetWithText(SnackBarAction, 'Undo'));
    await _reload(tester);
    expect(find.byKey(Key('plan-cover-$eatingOut')), findsOneWidget);
    expect(find.byKey(Key('plan-raise-$eatingOut')), findsOneWidget);
  });

  testAppWidgets('History shows past months and this month\'s changes', (
    tester,
  ) async {
    final db = openTestDatabase();
    await tester.runAsync(() async {
      await seedNovember(db, start: DateTime.utc(2026, 10));
      final account = (await db.select(db.accounts).get()).first.id;
      await spend(db, account, 'eating_out', 4000, DateTime.utc(2026, 10, 9));
    });
    await pumpScreen(tester, db, const PlanScreen());
    final eatingOut = await tester.runAsync(() => categoryId(db, 'eating_out'));

    final eating = find.byKey(Key('plan-category-$eatingOut'));
    await tester.ensureVisible(eating);
    await tester.tap(eating);
    await tester.pumpAndSettle();
    final cover = find.byKey(Key('plan-cover-$eatingOut'));
    await Scrollable.ensureVisible(tester.element(cover), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(cover);
    await _reload(tester);

    final more = find.byKey(Key('plan-more-$eatingOut'));
    await Scrollable.ensureVisible(tester.element(more), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('plan-history-open')));
    await _reload(tester);

    final sheet = find.byKey(const Key('plan-history'));
    Finder inSheet(String text) =>
        find.descendant(of: sheet, matching: find.text(text));
    expect(sheet, findsOneWidget);
    expect(inSheet('Oct 2026'), findsOneWidget);
    expect(inSheet('4,000 of 5,000'), findsOneWidget);
    expect(inSheet('From Transport'), findsOneWidget);
    expect(inSheet('+1,420'), findsOneWidget);
  });

  testAppWidgets('this month shows where it is heading', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedNovember(db));
    await pumpScreen(tester, db, const PlanScreen());
    // 26 Nov: Rent paid as planned (15,000); Eating out 6,420 and
    // Transport 6,960 carry on at their pace to 7,407 and 8,030: about
    // 30,400 against 32,000 planned.
    final estimate = tester.widget<Text>(
      find.byKey(const Key('plan-estimate')),
    );
    expect(estimate.data, 'Heading for 30,400, 1,600 under');
  });

  testAppWidgets('New budget is a monthly amount for a category', (
    tester,
  ) async {
    final db = openTestDatabase();
    await pumpScreen(tester, db, const PlanScreen());
    await tester.tap(find.byKey(const Key('plan-empty-new')));
    await tester.pumpAndSettle();

    expect(find.text('Create budget'), findsWidgets);
    expect(find.text('Repeats'), findsNothing);
    expect(find.text('How often'), findsNothing);
    expect(find.text('First due date'), findsNothing);
    // Name, then the amount each month.
    await tester.enterText(find.byType(TextFormField).at(0), 'Lunch');
    await tester.enterText(find.byType(TextFormField).at(1), '3000');
    expect(find.text('Each month'), findsOneWidget);
    // A budget watches a category.
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Pick a category.'), findsOneWidget);
    expect(
      (await tester.runAsync(() => db.select(db.recurring).get()))!,
      isEmpty,
    );

    await tester.ensureVisible(find.byKey(const Key('plan-item-category')));
    await tester.tap(find.byKey(const Key('plan-item-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eating out').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await _reload(tester);
    final saved = (await tester.runAsync(
      () => db.select(db.recurring).getSingle(),
    ))!;
    expect(saved.name, 'Lunch');
    expect(saved.amountMinor, 300000);
    expect(saved.frequency, RecurrenceFrequency.monthly);
    // From the start of the month shown, not today.
    expect(
      saved.startDate.isAtSameMomentAs(CalendarDate(2026, 11, 1).startInstant),
      isTrue,
    );
  });

  testAppWidgets('a budget breaks down into parts that never add to it', (
    tester,
  ) async {
    final db = openTestDatabase();
    late int transport;
    late int uber;
    await tester.runAsync(() async {
      await seedNovember(db);
      transport = await categoryId(db, 'transport');
      uber = await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(
              name: 'Uber',
              type: CategoryType.expense,
              isDailySpending: const Value(true),
              parentId: Value(transport),
            ),
          );
      final account = (await db.select(db.accounts).get()).first.id;
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: account,
              occurredAt: DateTime.utc(2026, 11, 13, 9),
              amountMinor: 200000,
              direction: TransactionDirection.outflow,
              kind: const Value(TransactionKind.till),
              categoryOverrideId: Value(uber),
              source: TransactionSource.sms,
            ),
          );
    });
    await pumpScreen(tester, db, const PlanScreen());

    await tester.tap(find.text('Transport').first);
    await tester.pumpAndSettle();
    final split = find.byKey(Key('plan-split-$transport'));
    await tester.ensureVisible(split);
    expect(find.text('Break down'), findsOneWidget);
    await tester.tap(split);
    await tester.pumpAndSettle();

    // Its subcategory is offered, and the whole budget is suggested.
    expect(find.byKey(Key('plan-part-sub-$uber')), findsOneWidget);
    final amount = find.descendant(
      of: find.byKey(const Key('plan-part-amount')),
      matching: find.byType(TextFormField),
    );
    expect(find.text('12000'), findsOneWidget);
    await tester.enterText(amount, '4000');
    await tester.tap(find.byKey(const Key('plan-part-save')));
    await _reload(tester);

    expect(find.text('PARTS'), findsOneWidget);
    expect(
      find.textContaining('2,000 of 4,000', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('8,000 not in a part'), findsOneWidget);
    // The budget plans what it did.
    expect(
      find.textContaining('8,960 of 12,000', findRichText: true),
      findsOneWidget,
    );

    // A new part makes its subcategory.
    final add = find.byKey(Key('plan-split-$transport'));
    await tester.ensureVisible(add);
    expect(find.text('Add part'), findsOneWidget);
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('plan-part-name')), 'Matatu');
    await tester.enterText(amount, '3000');
    await tester.tap(find.byKey(const Key('plan-part-save')));
    await _reload(tester);
    expect(
      find.textContaining('0 of 3,000', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('5,000 not in a part'), findsOneWidget);
    final matatu = (await tester.runAsync(
      () => (db.select(
        db.categories,
      )..where((c) => c.name.equals('Matatu'))).getSingle(),
    ))!;
    expect(matatu.parentId, transport);

    // Removing a part.
    final row = find.byKey(Key('plan-part-$uber'));
    await Scrollable.ensureVisible(tester.element(row), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('plan-part-remove')));
    await _reload(tester);
    expect(find.byKey(Key('plan-part-$uber')), findsNothing);
    expect(find.text('9,000 not in a part'), findsOneWidget);
  });

  testAppWidgets('an archived budget leaves Plan and comes back on restore', (
    tester,
  ) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedNovember(db));
    await pumpScreen(tester, db, const PlanScreen());
    final eatingOut = await tester.runAsync(() => categoryId(db, 'eating_out'));

    final eating = find.text('Eating out').first;
    await tester.ensureVisible(eating);
    await tester.tap(eating);
    await tester.pumpAndSettle();
    final more = find.byKey(Key('plan-more-$eatingOut'));
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive'));
    await _reload(tester);

    expect(find.text('Eating out archived'), findsOneWidget);
    expect(find.byKey(Key('plan-category-$eatingOut')), findsNothing);
    // Its spending is now not in a budget.
    await tester.scrollUntilVisible(
      find.text('Not in a budget'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Not in a budget'), findsOneWidget);
    final archived = find.byKey(const Key('plan-archived'));
    await tester.ensureVisible(archived);
    expect(find.text('Archived · 1'), findsOneWidget);
    await tester.tap(archived);
    await tester.pumpAndSettle();

    final row = (await tester.runAsync(
      () => db.select(db.budgetArchives).getSingle(),
    ))!;
    final restore = find.byKey(Key('plan-restore-${row.id}'));
    await Scrollable.ensureVisible(tester.element(restore), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(restore);
    await _reload(tester);
    expect(find.byKey(Key('plan-category-$eatingOut')), findsOneWidget);
    expect(find.text('Archived · 1'), findsNothing);
    // Its lines were kept.
    expect(find.textContaining('of 5,000', findRichText: true), findsOneWidget);
  });

  testAppWidgets('a budget that rolls over shows what was left last month, '
      'and the day-to-day pot stays the same', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(
      () => seedNovember(db, start: DateTime.utc(2026, 10)),
    );
    await pumpScreen(tester, db, const PlanScreen());
    final transport = await tester.runAsync(() => categoryId(db, 'transport'));
    final dayToDay = (await tester.runAsync(
      () => DriftPlanRepository(db).monthPlan(YearMonth(2026, 11)),
    ))!.dayToDayBudgetMinor;

    final row = find.byKey(Key('plan-category-$transport'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('plan-carry-$transport')), findsNothing);
    final more = find.byKey(Key('plan-more-$transport'));
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('plan-rollover')));
    await _reload(tester);

    // Nothing was spent on transport in October.
    expect(find.text('What is left carries over'), findsOneWidget);
    expect(find.text('+12,000 from Oct'), findsOneWidget);
    expect(
      (await tester.runAsync(
        () => DriftPlanRepository(db).monthPlan(YearMonth(2026, 11)),
      ))!.dayToDayBudgetMinor,
      dayToDay,
    );

    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('plan-rollover')));
    await _reload(tester);
    expect(find.byKey(Key('plan-carry-$transport')), findsNothing);
    expect(
      await tester.runAsync(() => db.select(db.budgetRollovers).get()),
      isEmpty,
    );
  });
}
