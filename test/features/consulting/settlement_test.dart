import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_rates_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

/// A synthetic EUR invoice, EUR 1,320.00 (22 days at EUR 60), issued 31
/// Oct 2026 at a confirmed 147.34 (KES 194,488.80), paid in full on 20
/// Nov as KES 195,808.80 (148.34), with a statutory rate of 148.10 kept
/// beside it. Returns the invoice id.
Future<int> settledInvoice(
  WidgetTester tester,
  AppDatabase db,
  DateTime at, {
  bool statutory = true,
}) async {
  late int out;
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
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, 10, 2),
      minutes: 22 * 480,
      task: 'Advisory',
      at: at,
    );
    final issued = CalendarDate(2026, 10, 31);
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: issued,
      requestId: 'oct',
      at: at,
    );
    await repo.confirmRates(
      id,
      fees: RateChoice.entered(
        from: 'EUR',
        to: 'KES',
        text: '147.34',
        effectiveFrom: issued,
      ),
      at: at,
    );
    await repo.issue(id, on: issued);
    final paid = CalendarDate(2026, 11, 20);
    await repo.allocate(
      id,
      on: paid,
      amountMinor: 132000,
      at: at,
      receivedMinor: 19580880,
      receivedCurrency: 'KES',
      typedSettlementRate: '148.34',
      statutory: statutory
          ? RateChoice.entered(
              from: 'EUR',
              to: 'KES',
              text: '148.10',
              effectiveFrom: paid,
            )
          : null,
    );
    out = id;
  });
  return out;
}

void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 11, 27, 9);

  setUp(() => db = openTestDatabase());

  Future<void> pump(WidgetTester tester, int id) async {
    tester.view.physicalSize = const Size(900, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: InvoiceRatesScreen(invoiceId: id),
        ),
      ),
    );
    await settleFrames(tester);
  }

  testAppWidgets('settlement: invoice rate, rate received and realised FX', (
    tester,
  ) async {
    final id = await settledInvoice(tester, db, now);
    await pump(tester, id);
    final panel = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('settlement-') &&
          w is Padding,
    );
    await tester.ensureVisible(panel);
    expect(panel, findsOneWidget);
    expect(find.text('1 EUR = 148.34 KES'), findsOneWidget);
    expect(find.text('194,488.80'), findsOneWidget);
    expect(find.text('195,808.80'), findsOneWidget);
    expect(find.text('Realised FX gain'), findsOneWidget);
    expect(find.text('+ KES 1,320.00'), findsOneWidget);
    expect(find.text('1 EUR = 148.10 KES'), findsOneWidget);
    expect(find.text('Verify with KRA'), findsOneWidget);
    // The panel shows what the Books count.
    final fx = await tester.runAsync(
      () => ConsultingBillingRepository(db).realisedFx(id),
    );
    expect(fx, 132000);
  });

  testAppWidgets('no statutory rate recorded is said, never invented', (
    tester,
  ) async {
    final id = await settledInvoice(tester, db, now, statutory: false);
    await pump(tester, id);
    await tester.ensureVisible(find.text('Not recorded for this payment'));
    expect(find.text('Not recorded for this payment'), findsOneWidget);
    expect(find.text('+ KES 1,320.00'), findsOneWidget);
  });
}
