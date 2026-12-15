import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/retainer_schedules_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/engagement_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/new_engagement_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';
import 'invoices_test.dart' show sampleInvoices;

// Mockups 20 (Create engagement) and 21 (link a drafted invoice to a
// retainer month). Synthetic data, at twice the text size.
void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 11, 27, 9);

  setUp(() => db = openTestDatabase());

  Future<void> pump(WidgetTester tester, String start) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    int id(GoRouterState s) => int.parse(s.pathParameters['id']!);
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(
          path: '/new/:id',
          builder: (_, s) => NewEngagementScreen(clientId: id(s)),
        ),
        GoRoute(
          path: '/stock/consulting/engagement/:id',
          builder: (_, s) => EngagementScreen(engagementId: id(s)),
        ),
        GoRoute(
          path: '/stock/consulting/invoice/:id',
          builder: (_, s) => Scaffold(body: Text('invoice ${id(s)}')),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await settleFrames(tester);
    await settleFrames(tester);
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await settleFrames(tester);
  }

  Future<void> type(WidgetTester tester, Key key, String text) async {
    final field = find.descendant(
      of: find.byKey(key),
      matching: find.byType(EditableText),
    );
    await tester.ensureVisible(field);
    await tester.enterText(field, text);
    await tester.pump();
  }

  testAppWidgets('create an engagement with a day rate and a retainer '
      '(mockup 20)', (tester) async {
    await sampleInvoices(tester, db, now);
    await pump(tester, '/new/1');
    expect(find.text('Step 1 of 2 · Client and terms'), findsOneWidget);
    await type(tester, const Key('engagement-name'), 'Q4 advisory');
    await type(tester, const Key('engagement-quote'), '4800');
    await tap(tester, find.byKey(const Key('engagement-next')));
    expect(find.text('Step 2 of 2 · Rate and retainer'), findsOneWidget);
    await type(tester, const Key('engagement-rate'), '60');
    expect(find.text('4 h = 0.5 day'), findsOneWidget);
    await tap(tester, find.byKey(const Key('engagement-retainer-on')));
    await type(tester, const Key('engagement-retainer-amount'), '1200');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('engagement-preview')), findsOneWidget);
    await tap(tester, find.byKey(const Key('engagement-create')));
    await settleFrames(tester);

    final e = (await tester.runAsync(
      () => db.select(db.engagements).getSingle(),
    ))!;
    expect(e.name, 'Q4 advisory');
    expect(e.clientId, 1);
    expect(e.client, 'Northwind Sample');
    expect(e.currency, 'EUR');
    expect(e.quoteMinor, 480000);
    expect(e.dueDays, 15);
    expect(e.withholdingRate, isNull);
    final rate = (await tester.runAsync(
      () => (db.select(
        db.billingRates,
      )..where((r) => r.engagementId.equals(e.id))).getSingle(),
    ))!;
    expect(rate.unit, 'day');
    expect(rate.amountMinor, 6000);
    expect(rate.minutesPerDay, 480);
    expect(rate.effectiveFrom, 20261127);
    final months = (await tester.runAsync(
      () => db.select(db.retainerSchedules).get(),
    ))!;
    expect(months.map((m) => m.period).toList()..sort(), [
      '2026-12',
      '2027-01',
      '2027-02',
      '2027-03',
      '2027-04',
      '2027-05',
    ]);
    expect(months.map((m) => m.amountMinor).toSet(), {120000});
    // Opens the new engagement.
    expect(find.text('Retainer schedule'), findsOneWidget);
  });

  testAppWidgets('projects with the engagement rate or their own '
      '(mockup 20 B, schema 87)', (tester) async {
    await sampleInvoices(tester, db, now);
    await pump(tester, '/new/1');
    await type(tester, const Key('engagement-name'), 'Q4 advisory');
    await type(tester, const Key('engagement-quote'), '4800');
    await tap(tester, find.byKey(const Key('engagement-next')));
    await type(tester, const Key('engagement-rate'), '60');
    await tap(tester, find.byKey(const Key('engagement-project-add')));
    await type(tester, const Key('engagement-project-name-0'), 'Advisory');
    await tap(tester, find.byKey(const Key('engagement-project-add')));
    await type(tester, const Key('engagement-project-name-1'), 'Reporting');
    await type(tester, const Key('engagement-project-rate-1'), '70');
    expect(find.text('Empty: the engagement rate'), findsNWidgets(2));
    await tap(tester, find.byKey(const Key('engagement-create')));
    await settleFrames(tester);
    final projects = (await tester.runAsync(
      () => db.select(db.engagementProjects).get(),
    ))!;
    expect(
      [for (final p in projects) (p.name, p.rateMinor)],
      [('Advisory', null), ('Reporting', 7000)],
    );
    expect(tester.takeException(), isNull);
  });

  testAppWidgets('a name and a rate are asked for before creating', (
    tester,
  ) async {
    await sampleInvoices(tester, db, now);
    await pump(tester, '/new/1');
    await tap(tester, find.byKey(const Key('engagement-next')));
    expect(find.text('Enter a name'), findsOneWidget);
    expect(
      (await tester.runAsync(() => db.select(db.engagements).get()))!,
      isEmpty,
    );
  });

  testAppWidgets('link a drafted invoice to a retainer month, then unlink '
      'it while it is a draft (mockup 21)', (tester) async {
    await sampleInvoices(tester, db, now);
    late int e;
    late int draft;
    await tester.runAsync(() async {
      final repo = ConsultingBillingRepository(db);
      await repo.logTime(
        clientId: 1,
        date: CalendarDate(2026, 11, 2),
        minutes: 20 * 480,
        task: 'Advisory',
        at: now,
      );
      draft = await repo.draftForPeriod(
        clientId: 1,
        from: CalendarDate(2026, 11, 1),
        to: CalendarDate(2026, 11, 30),
        requestId: 'nov',
        at: now,
        reference: 'EUR',
      );
      e = await db
          .into(db.engagements)
          .insert(
            EngagementsCompanion.insert(
              client: 'Northwind Sample',
              name: 'Q4 advisory',
              currency: 'EUR',
              quoteMinor: 480000,
              createdAt: now,
              clientId: const Value(1),
            ),
          );
      await RetainerSchedulesRepository(db).plan(
        e,
        from: YearMonth(2026, 11),
        months: 2,
        amountMinor: 150000,
        currency: 'EUR',
      );
    });
    await pump(tester, '/stock/consulting/engagement/$e');
    expect(find.text('Link invoice'), findsNWidgets(2));
    await tap(tester, find.byKey(const Key('retainer-link-2026-11')));
    expect(find.text('Link an invoice to Nov 2026'), findsOneWidget);
    // Issued invoices are not offered; the draft's amount differs.
    expect(find.byKey(Key('retainer-draft-$draft')), findsOneWidget);
    expect(find.textContaining('amount differs'), findsOneWidget);
    await tap(tester, find.byKey(Key('retainer-draft-$draft')));
    await tap(tester, find.byKey(const Key('retainer-link-confirm')));

    final rows = (await tester.runAsync(
      () => RetainerSchedulesRepository(db).schedule(e),
    ))!;
    expect(rows.singleWhere((r) => r.period == '2026-11').invoiceId, draft);
    // Linking did not issue or number it.
    final inv = (await tester.runAsync(
      () => (db.select(
        db.invoices,
      )..where((i) => i.id.equals(draft))).getSingle(),
    ))!;
    expect(inv.status, 'draft');
    expect(find.byKey(const Key('retainer-open-2026-11')), findsOneWidget);
    expect(find.byKey(const Key('retainer-linked')), findsOneWidget);

    // The other month offers nothing: an invoice links to one month only.
    await tap(tester, find.byKey(const Key('retainer-link-2026-12')));
    expect(find.byKey(const Key('retainer-link-none')), findsOneWidget);
    await tap(tester, find.text('Cancel'));

    await tap(tester, find.byKey(const Key('retainer-menu-2026-11')));
    await tap(tester, find.byKey(const Key('retainer-unlink-2026-11')));
    final after = (await tester.runAsync(
      () => RetainerSchedulesRepository(db).schedule(e),
    ))!;
    expect(after.singleWhere((r) => r.period == '2026-11').invoiceId, isNull);
  });
}
