import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/currency/rates_client.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/engagement_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/expenses_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_rates_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/time_to_invoice_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/timesheet_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';
import '../../money_audit/consulting_october_acceptance_test.dart'
    show October, eurFromUsd;

/// An online rate service that must not be asked.
class _NoOnline implements RatesClient {
  int fetches = 0;

  @override
  Future<ExchangeRates?> fetch(String base) async {
    fetches++;
    return ExchangeRates.fromJson({
      'base': 'EUR',
      'rates': {'KES': 151.2},
    }, fetchedAt: DateTime.utc(2026, 11, 2));
  }
}

// Release gate §4: the owner's October invoice through the screens, from
// an engagement's time on the timesheet and the supplier costs on
// Expenses to the issued invoice at the consultant's rate. Synthetic
// names.
void main() {
  late AppDatabase db;
  late _NoOnline online;

  setUp(() {
    db = openTestDatabase();
    online = _NoOnline();
  });

  Future<void> pump(WidgetTester tester, DateTime now, String start) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    int id(GoRouterState s) => int.parse(s.pathParameters['id']!);
    final router = GoRouter(
      initialLocation: start,
      routes: [
        GoRoute(path: '/t', builder: (_, _) => const TimesheetScreen()),
        GoRoute(path: '/x', builder: (_, _) => const ExpensesScreen()),
        GoRoute(
          path: '/stock/consulting/engagement/:id',
          builder: (_, s) => EngagementScreen(engagementId: id(s)),
        ),
        GoRoute(
          path: '/stock/consulting/client/:id/to-invoice',
          builder: (_, s) => TimeToInvoiceScreen(clientId: id(s)),
        ),
        GoRoute(
          path: '/stock/consulting/invoice/:id',
          builder: (_, s) => InvoiceRatesScreen(invoiceId: id(s)),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          ratesClientProvider.overrideWithValue(online),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await settleFrames(tester);
    await settleFrames(tester);
  }

  testAppWidgets('October: timesheet, expenses, engagement, invoice', (
    tester,
  ) async {
    final setUpAt = DateTime.utc(2026, 10, 1, 9);
    late int client;
    late List<int> projects;
    late List<int> expenses;
    // Set up: the client, its day rate and three projects; 21 of the 22
    // days logged already; the two supplier costs recorded as given.
    await tester.runAsync(() async {
      final repo = ConsultingBillingRepository(db);
      client = await repo.addClient(
        name: October.client,
        defaultCurrency: 'EUR',
        at: setUpAt,
      );
      await repo.addDayRate(
        clientId: client,
        amountMinor: October.dayRateEur,
        currency: 'EUR',
        effectiveFrom: CalendarDate(2026, 1, 1),
        at: setUpAt,
      );
      projects = [
        for (final (name, _) in October.projects)
          await db
              .into(db.engagements)
              .insert(
                EngagementsCompanion.insert(
                  client: October.client,
                  name: name,
                  currency: 'EUR',
                  quoteMinor: 500000,
                  createdAt: setUpAt,
                  clientId: Value(client),
                ),
              ),
      ];
      final days = October.weekdays();
      var d = 0;
      for (final (i, (name, count)) in October.projects.indexed) {
        for (var k = 0; k < count; k++, d++) {
          if (d == days.length - 1) break; // Fri 30 Oct: logged on screen.
          await repo.logTime(
            clientId: client,
            date: days[d],
            minutes: 480,
            task: name,
            engagementId: projects[i],
            at: setUpAt,
          );
        }
      }
      expenses = [
        for (final (supplier, day, usd) in October.suppliers)
          await repo.addExpense(
            clientId: client,
            supplier: supplier,
            spentOn: CalendarDate(2026, 10, day),
            amountMinor: usd,
            currency: 'USD',
            at: setUpAt,
          ),
      ];
    });

    // 1. Timesheet, Fri 30 Oct: the last day on the Advisory project.
    await pump(tester, DateTime.utc(2026, 10, 30, 17), '/t');
    await tester.tap(find.byKey(const Key('timesheet-add')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('entry-engagement')));
    await settleFrames(tester);
    await tester.tap(find.text('Advisory').last);
    await settleFrames(tester);
    await tester.enterText(find.byKey(const Key('entry-task')), 'Advisory');
    await tester.tap(find.byKey(const Key('entry-8h')));
    await settleFrames(tester);
    expect(find.text('This entry: EUR 60.00'), findsOneWidget);
    await tester.tap(find.byKey(const Key('entry-save')));
    await settleFrames(tester);
    final hours = (await tester.runAsync(
      () => db.select(db.hourEntries).get(),
    ))!;
    expect(hours, hasLength(October.days));
    expect(hours.last.engagementId, projects.last);
    expect(hours.fold(0, (s, h) => s + h.minutes), October.hours * 60);

    // 2. Expenses: each approved for the EUR the consultant worked out
    // at their typed USD/EUR basis, paid on the client's behalf.
    await pump(tester, DateTime.utc(2026, 11, 2, 9), '/x');
    for (final (i, (supplier, _, usd)) in October.suppliers.indexed) {
      await tester.tap(find.text(supplier));
      await settleFrames(tester);
      final eur = eurFromUsd(usd);
      final typed = '${eur ~/ 100}.${(eur % 100).toString().padLeft(2, '0')}';
      await tester.enterText(find.byKey(const Key('approve-amount')), typed);
      await tester.tap(find.byKey(const Key('basis-on_behalf')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('approve-save')));
      await tester.tap(find.byKey(const Key('approve-save')));
      await settleFrames(tester);
      final e = (await tester.runAsync(
        () => ConsultingBillingRepository(db).expense(expenses[i]),
      ))!;
      expect((e.reimbursedMinor, e.basis), (eur, 'on_behalf'));
    }
    expect(find.text('EUR 249.39'), findsWidgets);

    // 3. The Advisory engagement: its 32 hours, then bill unbilled time.
    await pump(
      tester,
      DateTime.utc(2026, 11, 2, 9),
      '/stock/consulting/engagement/${projects.last}',
    );
    expect(find.text('Advisory'), findsWidgets);
    expect(find.text('32.0 h'), findsNWidgets(2)); // logged and unbilled
    await tester.tap(find.byKey(const Key('engagement-bill')));
    await settleFrames(tester);
    await settleFrames(tester);

    // 4. Invoice preparation: the whole client, both costs; preview drafts.
    expect(find.text('Preview · 176.0 h + 2 expenses'), findsOneWidget);
    await tester.tap(find.byKey(const Key('to-invoice-preview')));
    await settleFrames(tester);
    await settleFrames(tester);
    expect(find.text('Draft invoice'), findsOneWidget);
    expect(find.text('EUR 1,569.39'), findsWidgets);

    // 5. The consultant's EUR/KES 147.34, typed; online never asked.
    await tester.tap(find.byKey(const Key('rates-change-fees')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('rate-option-manual')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('rate-field')), October.eurKes);
    await tester.pump();
    await tester.tap(find.byKey(const Key('rate-use')));
    await settleFrames(tester);
    expect(find.text('1 EUR = 147.34 KES'), findsWidgets);
    expect(find.text('Entered by you'), findsWidgets);
    expect(find.textContaining('231,233.92'), findsWidgets);
    await tester.ensureVisible(find.byKey(const Key('rates-confirm')));
    await tester.tap(find.byKey(const Key('rates-confirm')));
    await settleFrames(tester);
    await tester.ensureVisible(find.byKey(const Key('rates-issue')));
    await tester.tap(find.byKey(const Key('rates-issue')));
    await settleFrames(tester);
    expect(find.textContaining('· Issued'), findsOneWidget);
    expect(online.fetches, 0, reason: 'online rates only when asked');

    final inv = (await tester.runAsync(
      () async => (await db.select(db.invoices).get()).single,
    ))!;
    expect(
      (inv.number, inv.status, inv.feesMinor, inv.costsMinor),
      ('INV-2026-001', 'issued', October.feesEur, October.reimbursedEur),
    );
    expect(inv.fxRateMicros, 147340000);
    final ref = (await tester.runAsync(
      () => ConsultingBillingRepository(db).referenceAmounts(inv.id),
    ))!;
    expect(ref.total, October.totalKes);
  });
}
