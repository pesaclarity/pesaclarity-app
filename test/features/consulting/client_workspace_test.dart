import 'package:drift/drift.dart' show Value;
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
import 'package:pesaclarity/src/features/consulting/presentation/client_workspace_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/engagement_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_rates_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/time_to_invoice_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';
import 'invoices_test.dart' show sampleInvoices;

// Mockups 05, 06 and 07: client workspace with the KRA PIN and merge
// review, engagement detail, and time to invoice. Synthetic data.
void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 11, 27, 9);

  setUp(() => db = openTestDatabase());

  Future<void> pump(WidgetTester tester, String start) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    int id(GoRouterState s, String k) => int.parse(s.pathParameters[k]!);
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(
          path: '/c/:id',
          builder: (_, s) => ClientWorkspaceScreen(clientId: id(s, 'id')),
        ),
        GoRoute(
          path: '/stock/consulting/client/:id',
          builder: (_, s) => ClientWorkspaceScreen(clientId: id(s, 'id')),
        ),
        GoRoute(
          path: '/stock/consulting/client/:id/merge/:other',
          builder: (_, s) =>
              MergeReviewScreen(keptId: id(s, 'id'), mergedId: id(s, 'other')),
        ),
        GoRoute(
          path: '/stock/consulting/client/:id/to-invoice',
          builder: (_, s) => TimeToInvoiceScreen(clientId: id(s, 'id')),
        ),
        GoRoute(
          path: '/stock/consulting/engagement/:id',
          builder: (_, s) => EngagementScreen(engagementId: id(s, 'id')),
        ),
        GoRoute(
          path: '/stock/consulting/invoice/:id',
          builder: (_, s) => InvoiceRatesScreen(invoiceId: id(s, 'id')),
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

  testAppWidgets('balance per currency, KRA PIN added and masked', (
    tester,
  ) async {
    await sampleInvoices(tester, db, now);
    await pump(tester, '/c/1');
    expect(find.text('Northwind Sample'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('client-balance-EUR')),
        matching: find.text('EUR 2,760.00'),
      ),
      findsOneWidget,
    );
    expect(find.text('2 open invoices'), findsOneWidget);
    expect(find.text('No KRA PIN'), findsOneWidget);
    await tester.tap(find.byKey(const Key('client-kra-pin-edit')));
    await settleFrames(tester);
    await tester.enterText(
      find.byKey(const Key('client-kra-pin-field')),
      'bad',
    );
    await tester.tap(find.byKey(const Key('client-kra-pin-save')));
    await settleFrames(tester);
    expect(find.text('A or P, nine digits and a letter'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('client-kra-pin-field')),
      'p051234567t',
    );
    await tester.tap(find.byKey(const Key('client-kra-pin-save')));
    await settleFrames(tester);
    await settleFrames(tester);
    expect(find.text('PIN P05•••••7T'), findsOneWidget);
    await tester.tap(find.byKey(const Key('client-filter-payment')));
    await settleFrames(tester);
    expect(find.textContaining('sent'), findsNothing);
  });

  testAppWidgets('a duplicate is reviewed and merged only on confirm', (
    tester,
  ) async {
    await sampleInvoices(tester, db, now);
    await tester.runAsync(
      () =>
          ConsultingBillingRepository(db)
              .addClient(name: 'northwind sample', at: now),
    );
    await pump(tester, '/stock/consulting/client/1');
    await tester.tap(find.byKey(const Key('client-review-2')));
    await settleFrames(tester);
    await settleFrames(tester);
    expect(find.text('Merge clients?'), findsOneWidget);
    expect(find.byKey(const Key('merge-impact')), findsOneWidget);
    expect(
      await tester.runAsync(() => db.select(db.clientMerges).get()),
      isEmpty,
    );
    await tester.ensureVisible(find.byKey(const Key('merge-confirm')));
    await tester.tap(find.byKey(const Key('merge-confirm')));
    await settleFrames(tester);
    final merges = await tester.runAsync(
      () => db.select(db.clientMerges).get(),
    );
    expect(merges, hasLength(1));
  });

  testAppWidgets('pick time, preview a draft with no number', (tester) async {
    late int a;
    await tester.runAsync(() async {
      final repo = ConsultingBillingRepository(db);
      final c = await repo.addClient(
        name: 'Tana Sample',
        defaultCurrency: 'USD',
        at: now,
      );
      await repo.addDayRate(
        clientId: c,
        amountMinor: 80000,
        currency: 'USD',
        effectiveFrom: CalendarDate(2026, 1, 1),
        at: now,
      );
      a = await repo.logTime(
        clientId: c,
        date: CalendarDate(2026, 11, 2),
        minutes: 480,
        task: 'Field work',
        at: now,
      );
      await repo.logTime(
        clientId: c,
        date: CalendarDate(2026, 11, 3),
        minutes: 240,
        task: 'Drafting',
        at: now,
      );
    });
    await pump(tester, '/stock/consulting/client/1/to-invoice');
    expect(find.text('Preview · 12.0 h'), findsOneWidget);
    await tester.tap(find.byKey(Key('to-invoice-entry-${a + 1}')));
    await settleFrames(tester);
    expect(find.text('Preview · 8.0 h'), findsOneWidget);
    await tester.tap(find.byKey(const Key('to-invoice-preview')));
    await settleFrames(tester);
    await settleFrames(tester);
    expect(find.text('Draft invoice'), findsOneWidget);
    final inv = (await tester.runAsync(() => db.select(db.invoices).get()))!
        .single;
    expect(inv.feesMinor, 80000);
    expect(inv.status, 'draft');
  });

  testAppWidgets('engagement budget, billed and collected in its currency', (
    tester,
  ) async {
    await sampleInvoices(tester, db, now);
    await tester.runAsync(() async {
      final e = await db
          .into(db.engagements)
          .insert(
            EngagementsCompanion.insert(
              client: 'Northwind Sample',
              name: 'Supply review',
              currency: 'EUR',
              quoteMinor: 500000,
              createdAt: now,
              clientId: const Value(1),
            ),
          );
      await (db.update(db.hourEntries)..where((h) => h.invoiceId.equals(1)))
          .write(HourEntriesCompanion(engagementId: Value(e)));
    });
    await pump(tester, '/stock/consulting/engagement/1');
    expect(find.text('Supply review'), findsOneWidget);
    expect(find.text('EUR 5,000.00'), findsOneWidget);
    expect(
      find.text(
        'Collected EUR 0.00 · Billed, not paid EUR 1,440.00 · Left to bill '
        'EUR 3,560.00',
      ),
      findsOneWidget,
    );
    expect(find.text('192.0 h'), findsOneWidget);
  });

  testAppWidgets('retainer schedule: planned months, one sent with its '
      'invoice, kept months never overwritten (mockup 06 C)', (tester) async {
    await sampleInvoices(tester, db, now);
    late int e;
    await tester.runAsync(() async {
      e = await db
          .into(db.engagements)
          .insert(
            EngagementsCompanion.insert(
              client: 'Northwind Sample',
              name: 'Monthly retainer',
              currency: 'EUR',
              quoteMinor: 900000,
              createdAt: now,
              clientId: const Value(1),
            ),
          );
    });
    await pump(tester, '/stock/consulting/engagement/$e');
    expect(find.text('No monthly retainer planned.'), findsOneWidget);
    expect(find.text('Too early to tell'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('retainer-plan')));
    await tester.tap(find.byKey(const Key('retainer-plan')));
    await settleFrames(tester);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('retainer-amount')),
        matching: find.byType(TextField),
      ),
      '1500',
    );
    await tester.enterText(find.byKey(const Key('retainer-months')), '3');
    await tester.tap(find.byKey(const Key('retainer-save')));
    await settleFrames(tester);
    await settleFrames(tester);
    final rows = (await tester.runAsync(
      () => db.select(db.retainerSchedules).get(),
    ))!;
    expect(rows.map((r) => r.amountMinor), [150000, 150000, 150000]);
    expect(find.text('Link invoice'), findsNWidgets(3));

    // Planning again with another amount keeps what is kept.
    await tester.runAsync(() async {
      await RetainerSchedulesRepository(db).plan(
        e,
        from: YearMonth(
          int.parse(rows.first.period.substring(0, 4)),
          int.parse(rows.first.period.substring(5)),
        ),
        months: 1,
        amountMinor: 999,
        currency: 'EUR',
      );
      await RetainerSchedulesRepository(db)
          .linkInvoice(e, rows.first.period, 1);
    });
    final again = (await tester.runAsync(
      () => db.select(db.retainerSchedules).get(),
    ))!;
    expect(again.first.amountMinor, 150000);
    expect(again.first.invoiceId, 1);
  });
}
