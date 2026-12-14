import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_rates_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/new_invoice_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

/// October 2026 for a synthetic EUR client at EUR 60 a day: 120 h of
/// Data audit and 56 h of Reporting, and two approved supplier costs
/// (USD 116.00 → EUR 109.86, USD 147.35 → EUR 139.53).
Future<void> sampleOctober(
  WidgetTester tester,
  AppDatabase db,
  DateTime at,
) async {
  await tester.runAsync(() async {
    final repo = ConsultingBillingRepository(db);
    final client = await repo.addClient(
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
    for (final (task, hours) in [('Data audit', 120), ('Reporting', 56)]) {
      await repo.logTime(
        clientId: client,
        date: CalendarDate(2026, 10, 5),
        minutes: hours * 60,
        task: task,
        at: at,
      );
    }
    for (final (supplier, day, usd, eur) in [
      ('Lakeside Cloud Ltd', 3, 11600, 10986),
      ('Meridian Docs Inc', 18, 14735, 13953),
    ]) {
      final id = await repo.addExpense(
        clientId: client,
        supplier: supplier,
        spentOn: CalendarDate(2026, 10, day),
        amountMinor: usd,
        currency: 'USD',
        at: at,
      );
      await repo.approveExpense(id, amountMinor: eur, currency: 'EUR');
    }
  });
}

void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 11, 2, 9);

  setUp(() => db = openTestDatabase());

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const NewInvoiceScreen()),
        GoRoute(
          path: '/stock/consulting/invoice/:id',
          builder: (_, s) =>
              InvoiceRatesScreen(invoiceId: int.parse(s.pathParameters['id']!)),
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
  }

  testAppWidgets('last month found, then one draft with its lines', (
    tester,
  ) async {
    await sampleOctober(tester, db, now);
    await pump(tester);
    expect(find.text('1 Oct – 31 Oct 2026'), findsOneWidget);
    expect(find.text('176 h'), findsOneWidget);
    expect(find.text('2 entries'), findsOneWidget);
    expect(find.text('EUR 249.39'), findsOneWidget);
    await tester.tap(find.byKey(const Key('new-invoice-build')));
    await settleFrames(tester);

    expect(find.text('Draft invoice'), findsOneWidget);
    // One fee line per rate (the repository groups by rate).
    expect(find.text('176 h · 22 days × EUR 60.00'), findsOneWidget);
    expect(find.text('Reimbursable expenses (2)'), findsOneWidget);
    expect(find.text('Lakeside Cloud Ltd · 3 Oct'), findsOneWidget);
    expect(find.text('USD 116.00'), findsOneWidget);
    expect(find.text('EUR 1,569.39'), findsOneWidget); // total
    expect(find.text('Tax · 0%'), findsOneWidget); // Nothing added.
    expect(find.text('EUR 0.00'), findsOneWidget);
  });

  testAppWidgets('nothing to bill once it is all on a draft', (tester) async {
    await sampleOctober(tester, db, now);
    await pump(tester);
    await tester.tap(find.byKey(const Key('new-invoice-build')));
    await settleFrames(tester);
    await tester.pageBack();
    await settleFrames(tester);
    expect(find.text('0 h'), findsOneWidget);
    expect(find.text('2'), findsOneWidget); // already billed, skipped
    expect(find.text('Nothing to bill in this period.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('new-invoice-build')))
          .onPressed,
      isNull,
    );
  });
}
