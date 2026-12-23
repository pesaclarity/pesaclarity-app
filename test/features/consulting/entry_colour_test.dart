// Owner decision (23 Dec 2026): a new work entry takes a colour after
// Billable: Default (the client's colour, stored as null) or a palette
// colour, stored as its key. The client's colour shows once, as Default,
// so only the other five follow it. The Work calendar's day dots paint
// the entry's colour, or the client's. Synthetic client and entries.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/ledger_parts.dart';
import 'package:pesaclarity/src/features/consulting/presentation/time_entry_sheet.dart';
import 'package:pesaclarity/src/features/consulting/presentation/work_calendar_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';
import 'package:pesaclarity/src/theme/calendar_palette.dart';

import '../../helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 16, 12);
final _today = CalendarDate.local(_now);

/// Northwind Sample at EUR 600 a day from 1 Jan 2026. Its id.
Future<int> _client(AppDatabase db) async {
  final repo = ConsultingBillingRepository(db);
  final id = await repo.addClient(
    name: 'Northwind Sample',
    defaultCurrency: 'EUR',
    at: _now,
  );
  await repo.addDayRate(
    clientId: id,
    amountMinor: 60000,
    currency: 'EUR',
    effectiveFrom: CalendarDate(2026, 1, 1),
    at: _now,
  );
  return id;
}

Future<void> _wait(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 100)),
  );
  await settleFrames(tester);
}

Future<void> _pump(WidgetTester tester, AppDatabase db, Widget home) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
      child: MaterialApp(theme: AppTheme.light, home: home),
    ),
  );
  await _wait(tester);
}

/// Opens a new entry for [client], logs 4h of Data audit with the
/// [swatches] tapped in turn; the colour stored.
Future<String?> _log(
  WidgetTester tester,
  AppDatabase db,
  int client,
  List<String> swatches,
) async {
  await _pump(
    tester,
    db,
    Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              showTimeEntrySheet(context, day: _today, clientId: client),
          child: const Text('Open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await _wait(tester);
  await tester.enterText(find.byKey(const Key('entry-task')), 'Data audit');
  await tester.tap(find.byKey(const Key('entry-4h')));
  await tester.pumpAndSettle();
  for (final s in swatches) {
    final swatch = find.byKey(Key('colour-$s'));
    await tester.ensureVisible(swatch);
    await tester.pumpAndSettle();
    expect(tester.getSize(swatch).width, greaterThanOrEqualTo(48));
    await tester.tap(swatch);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Colour $s, selected'), findsOneWidget);
  }
  await tester.ensureVisible(find.byKey(const Key('entry-save')));
  await tester.tap(find.byKey(const Key('entry-save')));
  await _wait(tester);
  final row = (await tester.runAsync(
    () => db.select(db.hourEntries).getSingle(),
  ))!;
  expect(row.minutes, 240);
  return row.colour;
}

/// The colours of the dots under day [day] of the month grid.
List<Color> _dots(WidgetTester tester, int day) => [
  for (final c in tester.widgetList<Container>(
    find.descendant(
      of: find.byKey(Key('calendar-day-$day')),
      matching: find.byType(Container),
    ),
  ))
    if (c.decoration case BoxDecoration(:final color?, shape: BoxShape.circle)
        when c.constraints?.maxWidth == 6)
      color,
];

void main() {
  testAppWidgets('Default is the client\'s colour, shown once: five follow', (
    tester,
  ) async {
    final db = openTestDatabase();
    final client = (await tester.runAsync(() => _client(db)))!;
    final own = clientColourKey(client);
    await _pump(
      tester,
      db,
      Scaffold(
        body: TimeEntrySheet(day: _today, clientId: client),
      ),
    );
    expect(find.text('Colour'), findsOneWidget);
    expect(find.byKey(const Key('colour-default')), findsOneWidget);
    expect(find.byKey(Key('colour-$own')), findsNothing);
    final others = [
      for (final k in calendarPaletteKeys)
        if (k != own) k,
    ];
    expect(others, hasLength(5));
    for (final k in others) {
      expect(find.byKey(Key('colour-$k')), findsOneWidget, reason: k);
    }
    // Seven would repeat the client's colour; six swatches in all.
    expect(find.bySemanticsLabel(RegExp(r'^Colour ')), findsNWidgets(6));
    final dot = tester.widget<Container>(
      find.descendant(
        of: find.byKey(const Key('colour-default')),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.decoration is BoxDecoration &&
              (w.decoration! as BoxDecoration).color != null,
        ),
      ),
    );
    expect((dot.decoration! as BoxDecoration).color, clientColour(client));
  });

  testAppWidgets('choosing a colour stores its key', (tester) async {
    final db = openTestDatabase();
    final client = (await tester.runAsync(() => _client(db)))!;
    final pick = calendarPaletteKeys.firstWhere(
      (k) => k != clientColourKey(client),
    );
    expect(await _log(tester, db, client, [pick]), pick);
  });

  testAppWidgets('Default stores null', (tester) async {
    final db = openTestDatabase();
    final client = (await tester.runAsync(() => _client(db)))!;
    final pick = calendarPaletteKeys.firstWhere(
      (k) => k != clientColourKey(client),
    );
    expect(await _log(tester, db, client, [pick, 'default']), isNull);
  });

  testAppWidgets(
    'day dots and rows paint the entry\'s colour, else the client\'s',
    (tester) async {
      final db = openTestDatabase();
      late int client;
      late int purple;
      await tester.runAsync(() async {
        final repo = ConsultingBillingRepository(db);
        client = await _client(db);
        purple = await repo.logTime(
          clientId: client,
          date: CalendarDate(2026, 12, 2),
          minutes: 240,
          task: 'Data audit',
          at: _now,
        );
        await repo.setEntryColour([purple], 'purple');
        await repo.logTime(
          clientId: client,
          date: CalendarDate(2026, 12, 3),
          minutes: 120,
          task: 'Review',
          at: _now,
        );
      });
      await _pump(tester, db, const WorkCalendarScreen());
      await tester.tap(find.byKey(const Key('calendar-span-month')));
      await _wait(tester);
      expect(_dots(tester, 2), [const Color(0xFF7C3AED)]);
      expect(_dots(tester, 3), [clientColour(client)]);
      expect(_dots(tester, 4), isEmpty);
      // The entry's row below the grid shows its colour too.
      final row = tester.widget<Container>(
        find.descendant(
          of: find.byKey(Key('calendar-entry-$purple')),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration! as BoxDecoration).shape == BoxShape.circle,
          ),
        ),
      );
      expect((row.decoration! as BoxDecoration).color, const Color(0xFF7C3AED));
    },
  );
}
