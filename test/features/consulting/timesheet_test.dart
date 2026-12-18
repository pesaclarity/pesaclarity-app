import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/consulting_clients_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/application/timesheet_providers.dart';
import 'package:pesaclarity/src/features/consulting/presentation/timesheet_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/app_fonts.dart';
import '../../helpers/test_app.dart';

/// A synthetic client at EUR 60 a day from 1 Jan 2026 with two entries
/// on Mon 30 Nov 2026 (5h, 3h) and one non-billable on Tue (0.5h).
Future<int> sampleWeek(WidgetTester tester, AppDatabase db, DateTime at) async {
  late int client;
  await tester.runAsync(() async {
    final repo = ConsultingBillingRepository(db);
    client = await repo.addClient(
      name: 'Northwind Sample',
      defaultCurrency: 'EUR',
      at: at,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: 6000,
      currency: 'EUR',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    final mon = CalendarDate(2026, 11, 30);
    for (final (task, minutes) in [('Data audit', 300), ('Client call', 180)]) {
      await repo.logTime(
        clientId: client,
        date: mon,
        minutes: minutes,
        task: task,
        at: at,
      );
    }
    await repo.logTime(
      clientId: client,
      date: mon.addDays(1),
      minutes: 30,
      task: 'Admin',
      billable: false,
      at: at,
    );
  });
  return client;
}

void main() {
  test('days are exact, never rounded', () {
    expect(daysText(176 * 60), '22');
    expect(daysText(240), '0.5');
    expect(daysText(510), '1.0625');
    expect(daysText(7), '≈ 0.0145');
  });

  group('timesheet', () {
    // The app's own fonts, so a title takes the width it takes on a phone.
    setUpAll(loadAppFonts);
    late AppDatabase db;
    final now = DateTime.utc(2026, 12, 1, 9);

    setUp(() => db = openTestDatabase());

    Future<void> pump(
      WidgetTester tester, {
      bool month = false,
      Size size = const Size(900, 2400),
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => TimesheetScreen(month: month),
          ),
          GoRoute(
            path: '/stock/consulting/invoice/:id',
            builder: (_, s) => Text('invoice ${s.pathParameters['id']}'),
          ),
        ],
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => now),
          ],
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await settleFrames(tester);
    }

    testAppWidgets('a week by day with billable and unbilled marks', (
      tester,
    ) async {
      await sampleWeek(tester, db, now);
      await pump(tester);
      expect(find.text('30 Nov – 6 Dec'), findsOneWidget);
      expect(find.text('MON 30 NOV · 8H'), findsOneWidget);
      expect(find.text('TUE 1 DEC · 0.5H'), findsOneWidget);
      expect(find.text('Billable'), findsNWidgets(2));
      expect(find.text('Unbilled'), findsNWidgets(2));
      expect(find.text('Non-billable'), findsOneWidget);
    });

    testAppWidgets(
      'on a phone the title fits; the other screens are under More',
      (tester) async {
        await pump(tester, size: const Size(360, 780));
        final title = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.text('Timesheet'),
          ),
        );
        expect(title.didExceedMaxLines, isFalse);
        expect(find.byKey(const Key('timesheet-calendar')), findsOneWidget);
        expect(find.byKey(const Key('timesheet-add')), findsOneWidget);
        await tester.tap(find.byKey(const Key('timesheet-more')));
        await tester.pumpAndSettle();
        expect(find.text('Consulting overview'), findsOneWidget);
        expect(find.text('Invoices'), findsOneWidget);
        expect(find.text('Expenses'), findsOneWidget);
      },
    );

    testAppWidgets('a new entry shows its read-only rate and amount', (
      tester,
    ) async {
      await sampleWeek(tester, db, now);
      await pump(tester);
      await tester.tap(find.byKey(const Key('timesheet-add')));
      await settleFrames(tester);
      await tester.enterText(
        find.byKey(const Key('entry-task')),
        'Stakeholder interviews',
      );
      await tester.tap(find.byKey(const Key('entry-4h')));
      await settleFrames(tester);
      expect(find.text('= 0.5 day'), findsOneWidget);
      expect(find.text('EUR 60.00 / day'), findsOneWidget);
      expect(find.text('This entry: EUR 30.00'), findsOneWidget);
      await tester.tap(find.byKey(const Key('entry-save')));
      await settleFrames(tester);
      expect(find.text('Stakeholder interviews'), findsOneWidget);
      expect(find.text('TUE 1 DEC · 4.5H'), findsOneWidget);
    });

    testAppWidgets('a project with its own rate shows that rate', (
      tester,
    ) async {
      final client = await sampleWeek(tester, db, now);
      await tester.runAsync(
        () => ConsultingClientsRepository(db).createEngagement(
          clientId: client,
          name: 'Q4 advisory',
          currency: 'EUR',
          quoteMinor: 480000,
          dueDays: 15,
          unit: 'day',
          rateMinor: 6000,
          effectiveFromKey: 20261001,
          at: now,
          projects: const [
            (name: 'Advisory', rateMinor: null),
            (name: 'Reporting', rateMinor: 7000),
          ],
        ),
      );
      await pump(tester);
      await tester.tap(find.byKey(const Key('timesheet-add')));
      await settleFrames(tester);
      await tester.tap(find.byKey(const Key('entry-engagement')));
      await settleFrames(tester);
      await tester.tap(find.text('Q4 advisory').last);
      await settleFrames(tester);
      Future<void> pick(String project) async {
        await tester.tap(find.byKey(const Key('entry-project')));
        await settleFrames(tester);
        await tester.tap(find.text(project).last);
        await settleFrames(tester);
      }

      await tester.tap(find.byKey(const Key('entry-4h')));
      await pick('Reporting');
      expect(find.text('EUR 70.00 / day'), findsOneWidget);
      expect(find.text("The project's own rate · read-only"), findsOneWidget);
      expect(find.text('This entry: EUR 35.00'), findsOneWidget);
      await pick('Advisory');
      expect(find.text('EUR 60.00 / day'), findsOneWidget);
      expect(find.text('This entry: EUR 30.00'), findsOneWidget);
    });

    testAppWidgets('a running timer shows, is left out, and stops', (
      tester,
    ) async {
      final client = await sampleWeek(tester, db, now);
      await tester.runAsync(
        () => ConsultingBillingRepository(db).startTimer(
          clientId: client,
          task: 'Data audit',
          at: now.subtract(const Duration(hours: 2, minutes: 14)),
        ),
      );
      await pump(tester);
      expect(find.text('Running · Data audit'), findsOneWidget);
      expect(find.text('02:14'), findsOneWidget);
      expect(find.text('TUE 1 DEC · 0.5H'), findsOneWidget);
      await tester.tap(find.byKey(const Key('timer-stop')));
      await settleFrames(tester);
      expect(find.text('Running · Data audit'), findsNothing);
      expect(find.text('TUE 1 DEC · 2.73H'), findsOneWidget); // 0.5 + 134m
    });

    testAppWidgets('several entries edited at once', (tester) async {
      await sampleWeek(tester, db, now);
      await pump(tester);
      await tester.longPress(find.text('Data audit'));
      await tester.pump();
      await tester.tap(find.text('Client call'));
      await tester.pump();
      expect(find.text('2 selected'), findsOneWidget);
      await tester.tap(find.byKey(const Key('timesheet-edit')));
      await settleFrames(tester);
      expect(find.text('Edit 2 entries'), findsWidgets);
      await tester.tap(find.byKey(const Key('bulk-billable')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('bulk-apply')));
      await settleFrames(tester);
      expect(find.text('Non-billable'), findsNWidgets(3));
      expect(find.text('Timesheet'), findsOneWidget);
    });

    testAppWidgets('copy last week into an empty week', (tester) async {
      await sampleWeek(tester, db, now);
      await pump(tester);
      await tester.tap(find.byKey(const Key('timesheet-next')));
      await settleFrames(tester);
      await tester.tap(find.byKey(const Key('timesheet-copy')));
      await settleFrames(tester);
      expect(find.text('Copied 3 entries'), findsOneWidget);
      expect(find.text('MON 7 DEC · 8H'), findsOneWidget);
    });

    testAppWidgets('the month in hours and exact days, then billed', (
      tester,
    ) async {
      await sampleWeek(tester, db, now);
      await pump(tester, month: true);
      await tester.tap(find.byKey(const Key('timesheet-back')));
      await settleFrames(tester);
      expect(find.text('November 2026'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const Key('month-hours'))).data,
        '8 h',
      );
      expect(find.text('= 1 day at 8h a day · 2 entries'), findsOneWidget);
      expect(find.text('5 h · 0.625 day'), findsOneWidget);
      await tester.tap(find.textContaining('Bill November'));
      await settleFrames(tester);
      expect(find.textContaining('invoice '), findsOneWidget);
    });
  });
}
