// Owner decision (23 Dec 2026): a bill takes a colour in its sheet, after
// the first due date: Default (the dot as it was, stored as null) or one
// of the six palette colours, stored as its key. The bills calendar's dot
// for the bill's day paints that colour. Synthetic bill.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/plan/presentation/bills_calendar_view.dart';
import 'package:pesaclarity/src/features/plan/presentation/plan_item_sheet.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';
import 'package:pesaclarity/src/theme/calendar_palette.dart';

import '../../helpers/test_app.dart';

/// Thursday 26 November 2026, 09:00 EAT.
final now = DateTime.utc(2026, 11, 26, 6);
final november = YearMonth(2026, 11);

/// Rent 32,000 a month, first due on 28 Nov, in [colour]. Its id.
Future<int> _rent(AppDatabase db, {String? colour}) async {
  final rent = (await (db.select(
    db.categories,
  )..where((c) => c.key.equals('rent'))).getSingle()).id;
  return db
      .into(db.recurring)
      .insert(
        RecurringCompanion.insert(
          name: 'Rent',
          categoryId: Value(rent),
          amountMinor: 3200000,
          frequency: RecurrenceFrequency.monthly,
          startDate: DateTime.utc(2026, 11, 27, 21),
          colour: Value(colour),
        ),
      );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _pump(WidgetTester tester, AppDatabase db, Widget body) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: body),
      ),
    ),
  );
  await _settle(tester);
}

/// Opens Rent's sheet, taps [swatch] and saves; the colour stored.
Future<String?> _choose(
  WidgetTester tester,
  AppDatabase db,
  int id,
  String swatch,
) async {
  await _pump(
    tester,
    db,
    Builder(
      builder: (context) => TextButton(
        onPressed: () => showPlanItemSheet(
          context,
          month: november,
          line: PlanLine(
            source: PlanLineSource.recurring,
            sourceId: id,
            name: 'Rent',
            amountMinor: 3200000,
            dueDate: CalendarDate(2026, 11, 28),
          ),
        ),
        child: const Text('Open'),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await _settle(tester);
  expect(find.text('Colour'), findsOneWidget);
  final key = find.byKey(Key('colour-$swatch'));
  await tester.ensureVisible(key);
  await tester.pumpAndSettle();
  final size = tester.getSize(key);
  expect(size.width, greaterThanOrEqualTo(48));
  expect(size.height, greaterThanOrEqualTo(48));
  await tester.tap(key);
  await tester.pumpAndSettle();
  expect(find.bySemanticsLabel('Colour $swatch, selected'), findsOneWidget);
  await tester.ensureVisible(find.text('Save'));
  await tester.tap(find.text('Save'));
  await _settle(tester);
  final row = (await tester.runAsync(
    () => (db.select(db.recurring)..where((r) => r.id.equals(id))).getSingle(),
  ))!;
  return row.colour;
}

/// The colour of the dot under day [day] on the bills calendar.
Color? _dot(WidgetTester tester, int day) {
  final boxes = tester.widgetList<Container>(
    find.descendant(
      of: find.byKey(Key('bills-day-$day')),
      matching: find.byType(Container),
    ),
  );
  return [
    for (final c in boxes)
      if (c.decoration case BoxDecoration(
        :final color?,
        shape: BoxShape.circle,
      ))
        color,
  ].singleOrNull;
}

void main() {
  testAppWidgets('choosing green stores its key', (tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() => _rent(db)))!;
    expect(await _choose(tester, db, id, 'green'), 'green');
  });

  testAppWidgets('Default stores null', (tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() => _rent(db, colour: 'green')))!;
    expect(await _choose(tester, db, id, 'default'), isNull);
  });

  testAppWidgets('the calendar dot paints the bill\'s colour', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => _rent(db, colour: 'green'));
    await _pump(
      tester,
      db,
      ListView(children: [BillsCalendarView(month: november)]),
    );
    expect(_dot(tester, 28), const Color(0xFF059669));
    expect(_dot(tester, 28), calendarPalette['green']);
  });

  testAppWidgets('with no colour, the dot is as before', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => _rent(db));
    await _pump(
      tester,
      db,
      ListView(children: [BillsCalendarView(month: november)]),
    );
    final onSurface = AppTheme.light.colorScheme.onSurface;
    expect(_dot(tester, 28), onSurface);
  });
}
