import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/currency/rates_client.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_rates_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

/// Online rates that count fetches; [kes] null means offline.
class _Rates implements RatesClient {
  double? kes;
  int fetches = 0;
  bool fail = false;

  @override
  Future<ExchangeRates?> fetch(String base) async {
    fetches++;
    if (fail) throw StateError('service down');
    final k = kes;
    if (k == null) return null;
    return ExchangeRates.fromJson({
      'base': 'EUR',
      'rates': {'KES': k},
    }, fetchedAt: DateTime.utc(2026, 12, 14, 7));
  }
}

/// A synthetic EUR client with an agreed rate from 1 Oct, 22 days of
/// October at EUR 60 a day, drafted with KES as the reference.
Future<(int, int)> draftedSample(
  WidgetTester tester,
  AppDatabase db,
  DateTime now, {
  bool agreed = true,
}) async {
  late (int, int) out;
  await tester.runAsync(() async {
    final repo = ConsultingBillingRepository(db);
    final client = await repo.addClient(
      name: 'Sample GmbH',
      defaultCurrency: 'EUR',
      at: now,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: 6000,
      currency: 'EUR',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: now,
    );
    if (agreed) {
      await repo.addPreferredRate(
        clientId: client,
        from: 'EUR',
        to: 'KES',
        rateMicros: 147340000,
        effectiveFrom: CalendarDate(2026, 10, 1),
        at: now,
      );
    }
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, 10, 5),
      minutes: 22 * 480,
      task: 'Advisory',
      at: now,
    );
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: CalendarDate(2026, 10, 31),
      requestId: 'r',
      at: now,
      reference: 'KES',
    );
    out = (client, id);
  });
  return out;
}

void main() {
  late AppDatabase db;
  late _Rates rates;
  final now = DateTime.utc(2026, 12, 14, 7);

  setUp(() {
    db = openTestDatabase();
    rates = _Rates();
  });

  Future<(int, int)> drafted(WidgetTester tester, {bool agreed = true}) =>
      draftedSample(tester, db, now, agreed: agreed);

  Future<void> pump(WidgetTester tester, int id) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          ratesClientProvider.overrideWithValue(rates),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: InvoiceRatesScreen(invoiceId: id),
        ),
      ),
    );
    await settleFrames(tester);
  }

  FilledButton button(WidgetTester tester, String key) =>
      tester.widget<FilledButton>(find.byKey(Key(key)));

  testAppWidgets('offline: the agreed rate, confirmed, then issued', (
    tester,
  ) async {
    final (_, id) = await drafted(tester);
    await pump(tester, id);
    expect(find.text('1 EUR = 147.34 KES'), findsOneWidget);
    expect(find.text('Client agreed rate · from 1 Oct'), findsOneWidget);
    expect(find.text('KES 194,488.80'), findsOneWidget); // 1,320 × 147.34
    expect(button(tester, 'rates-issue').onPressed, isNull);
    expect(find.text('Tick "I confirm these rates" to issue'), findsOneWidget);

    await tester.tap(find.byKey(const Key('rates-confirm')));
    await settleFrames(tester);
    expect(button(tester, 'rates-issue').onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('rates-issue')));
    await settleFrames(tester);
    expect(find.textContaining('· Issued'), findsOneWidget);
    expect(rates.fetches, 0, reason: 'never online unless asked');
    final inv = await tester.runAsync(
      () => ConsultingBillingRepository(db).invoice(id),
    );
    expect(inv!.fxRateMicros, 147340000);
  });

  testAppWidgets('a typed rate: checked, previewed and confirmed again', (
    tester,
  ) async {
    final (_, id) = await drafted(tester);
    await pump(tester, id);
    await tester.tap(find.byKey(const Key('rates-confirm')));
    await settleFrames(tester);

    await tester.tap(find.byKey(const Key('rates-change-fees')));
    await settleFrames(tester);
    expect(find.text('Rate for professional fees'), findsOneWidget);
    await tester.tap(find.byKey(const Key('rate-option-manual')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('rate-field')), '0');
    await tester.pump();
    expect(find.text('Rate must be more than 0'), findsOneWidget);
    expect(button(tester, 'rate-use').onPressed, isNull);
    await tester.enterText(find.byKey(const Key('rate-field')), '148.02');
    await tester.pump();
    expect(find.text('Preview: EUR 1,320.00 = KES 195,386.40'), findsOneWidget);
    expect(find.text('Use 148.02 for fees'), findsOneWidget);
    await tester.tap(find.byKey(const Key('rate-use')));
    await settleFrames(tester);

    expect(find.text('1 EUR = 148.02 KES'), findsOneWidget);
    expect(find.text('Entered by you'), findsOneWidget);
    // A changed rate must be confirmed again.
    expect(button(tester, 'rates-issue').onPressed, isNull);
    expect(rates.fetches, 0);
  });

  testAppWidgets('the other direction is kept as typed', (tester) async {
    final (_, id) = await drafted(tester, agreed: false);
    await pump(tester, id);
    expect(find.text('Choose'), findsWidgets);
    await tester.tap(find.byKey(const Key('rates-change-fees')));
    await settleFrames(tester);
    // Nothing agreed: entering a rate is the default.
    await tester.tap(find.byKey(const Key('rate-direction-in')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('rate-field')), '0.008');
    await tester.pump();
    expect(find.text('Use 125 for fees'), findsOneWidget);
  });

  testAppWidgets('online only on request, never applied by itself', (
    tester,
  ) async {
    final (client, id) = await drafted(tester, agreed: false);
    await pump(tester, id);
    await tester.tap(find.byKey(const Key('rates-change-fees')));
    await settleFrames(tester);
    expect(rates.fetches, 0);

    // Offline.
    await tester.tap(find.byKey(const Key('rate-online')));
    await settleFrames(tester);
    expect(rates.fetches, 1);
    expect(find.text('Offline — enter a rate'), findsOneWidget);

    // Online: a suggestion with Use; still manual until Use is tapped.
    rates.kes = 148.5;
    await tester.tap(find.byKey(const Key('rate-online')));
    await settleFrames(tester);
    expect(find.text('148.5 · suggestion'), findsOneWidget);
    expect(button(tester, 'rate-use').onPressed, isNull);
    await tester.tap(find.byKey(const Key('rate-online-use')));
    await tester.pump();
    expect(find.text('Use 148.5 for fees'), findsOneWidget);

    await tester.tap(find.byKey(const Key('rate-save-client')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('rate-use')));
    await settleFrames(tester);
    expect(find.text('Online suggestion · 14 Dec'), findsOneWidget);
    final options = await tester.runAsync(
      () =>
          ConsultingBillingRepository(db)
              .rateOptions(id, on: CalendarDate(2026, 12, 14)),
    );
    expect(options!.client!.rateMicros, 148500000);
    expect(client, isPositive);
  });

  testAppWidgets('a failed online check is the same as offline', (
    tester,
  ) async {
    final (_, id) = await drafted(tester, agreed: false);
    rates.fail = true;
    await pump(tester, id);
    await tester.tap(find.byKey(const Key('rates-change-fees')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('rate-online')));
    await settleFrames(tester);
    expect(find.text('Offline — enter a rate'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testAppWidgets('a failed issue says why and can be tried again', (
    tester,
  ) async {
    final (_, id) = await drafted(tester);
    await pump(tester, id);
    await tester.tap(find.byKey(const Key('rates-confirm')));
    await settleFrames(tester);
    // The confirmed rate goes missing behind the screen's back.
    await tester.runAsync(
      () => db.customStatement(
        'UPDATE invoices SET fx_snapshot_id = NULL WHERE id = ?',
        [id],
      ),
    );
    await tester.tap(find.byKey(const Key('rates-issue')));
    await settleFrames(tester);
    expect(find.byKey(const Key('rates-error')), findsOneWidget);
    expect(find.textContaining('· Issued'), findsNothing);
    expect(button(tester, 'rates-issue').onPressed, isNull);

    // Confirming again restores the rate; issuing then works.
    await tester.tap(find.byKey(const Key('rates-confirm')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('rates-issue')));
    await settleFrames(tester);
    expect(find.textContaining('· Issued'), findsOneWidget);
    expect(find.byKey(const Key('rates-error')), findsNothing);
  });

  testAppWidgets('the issue button names the number it will give', (
    tester,
  ) async {
    final (_, id) = await drafted(tester);
    await pump(tester, id);
    expect(find.text('Issue INV-2026-001'), findsOneWidget);
    expect(find.textContaining('assigns the next number'), findsOneWidget);
  });
}
