// Consultant-controlled exchange rates (doc 16 §5.1, mockup 18): the
// owner's acceptance tests 1–6, with currencies kept generic (USD, GBP,
// a 0-decimal currency, a non-KES home currency). Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/money.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/billing.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/consulting/billing/ledger.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

/// Fails any network use: billing must work offline.
class _NoNetwork extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      throw StateError('network used');
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  group('receiving currencies', receivingCurrencies);

  final at = DateTime.utc(2026, 11, 1, 9);
  final day = CalendarDate(2026, 10, 31);
  late AppDatabase db;
  late ConsultingBillingRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = ConsultingBillingRepository(db);
  });
  tearDown(() => db.close());

  /// A client billed in [currency] for [minutes] at [dayRate] a day.
  Future<(int, int)> drafted(
    String currency,
    int dayRate, {
    int minutes = 480,
    String reference = 'KES',
    String request = 'r',
  }) async {
    final client = await repo.addClient(
      name: 'Client $currency $request',
      defaultCurrency: currency,
      at: at,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: dayRate,
      currency: currency,
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, 10, 5),
      minutes: minutes,
      task: 'Work',
      at: at,
    );
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: day,
      requestId: request,
      at: at,
      reference: reference,
    );
    return (client, id);
  }

  RateChoice manual(String from, String to, String text) =>
      RateChoice.entered(from: from, to: to, text: text, effectiveFrom: day);

  test('1: a manual rate is used whatever an online rate says', () async {
    final (_, id) = await drafted('EUR', 6000);
    final online = RateChoice(
      from: 'EUR',
      to: 'KES',
      rateMicros: 150000000,
      source: RateSource.online,
      effectiveFrom: day,
    );
    expect(
      (await repo.suggestedRate(id, on: day, online: online))!.source,
      RateSource.online,
    );
    await repo.confirmRates(id, fees: manual('EUR', 'KES', '147.34'), at: at);
    final inv = await repo.issue(id, on: day);
    expect(inv.fxRateMicros, 147340000);
    expect((await repo.referenceAmounts(id)).fees, 884040); // 60 × 147.34
  });

  test('2: created and issued fully offline', () async {
    await HttpOverrides.runZoned(() async {
      final (_, id) = await drafted('USD', 50000);
      await repo.confirmRates(id, fees: manual('USD', 'KES', '129.5'), at: at);
      final inv = await repo.issue(id, on: day);
      expect(inv.status, 'issued');
      expect((await repo.referenceAmounts(id)).fees, 6475000);
    }, createHttpClient: _NoNetwork().createHttpClient);
  });

  test('3: a new client rate leaves issued invoices alone', () async {
    final (client, id) = await drafted('GBP', 40000);
    await repo.addPreferredRate(
      clientId: client,
      from: 'GBP',
      to: 'KES',
      rateMicros: 170000000,
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    final s = await repo.suggestedRate(id, on: day);
    expect((s!.source, s.rateMicros), (RateSource.client, 170000000));
    await repo.confirmRates(id, fees: s, at: at);
    await repo.issue(id, on: day);
    final before = await repo.referenceAmounts(id);
    await repo.addPreferredRate(
      clientId: client,
      from: 'GBP',
      to: 'KES',
      rateMicros: 180000000,
      effectiveFrom: CalendarDate(2026, 10, 1),
      at: at,
    );
    expect(await repo.referenceAmounts(id), before);
    expect(before.fees, 6800000);
    await expectLater(
      repo.confirmRates(id, fees: manual('GBP', 'KES', '1'), at: at),
      throwsStateError,
    );
  });

  test(
    '8: every offline option is offered apart, online only on request',
    () async {
      final (client, id) = await drafted('EUR', 6000);
      var options = await repo.rateOptions(id, on: day);
      expect(
        (options.engagement, options.client, options.lastUsed),
        (null, null, null),
      );
      await repo.addPreferredRate(
        clientId: client,
        from: 'EUR',
        to: 'KES',
        rateMicros: 147340000,
        effectiveFrom: CalendarDate(2026, 10, 1),
        at: at,
      );
      await repo.addPreferredRate(
        clientId: client,
        engagementId: 7,
        from: 'EUR',
        to: 'KES',
        rateMicros: 146000000,
        effectiveFrom: CalendarDate(2026, 10, 1),
        at: at,
      );
      options = await repo.rateOptions(id, on: day, engagementId: 7);
      expect(
        (options.client!.rateMicros, options.client!.source),
        (147340000, RateSource.client),
      );
      expect(
        (options.engagement!.rateMicros, options.engagement!.source),
        (146000000, RateSource.engagement),
      );
      // Nothing online unless asked; the suggestion follows the same order.
      expect(options.online, isNull);
      expect(options.suggested!.source, RateSource.engagement);
    },
  );

  test('4: a suggestion is overridden freely, only validity checked', () {
    for (final bad in ['', '0', '-1', 'NaN', '1e3', 'abc', '1.1234567']) {
      expect(() => manual('USD', 'KES', bad), throwsArgumentError, reason: bad);
    }
    expect(manual('USD', 'KES', '0.000001').rateMicros, 1);
    // Typed the other way round: kept canonically, typed figure kept.
    final r = RateChoice.entered(
      from: 'USD',
      to: 'KES',
      text: '0.008',
      inverse: true,
      effectiveFrom: day,
    );
    expect(
      (r.rateMicros, r.enteredText, r.enteredInverse),
      (125000000, '0.008', true),
    );
    expect(r.label, '1 USD = 125 KES · manual · 2026-10-31');
  });

  test('5: journal and reference figures use the approved snapshot', () async {
    final (_, id) = await drafted('EUR', 6000);
    await repo.confirmRates(id, fees: manual('EUR', 'KES', '147.34'), at: at);
    await repo.issue(id, on: day);
    final figures = await repo.figuresOf(id);
    expect(figures.reference!.rateMicros, 147340000);
    expect(figures.feesReferenceMinor, (await repo.referenceAmounts(id)).fees);
    final journal = await repo.journal(id);
    expect(journal.fold(0, (s, p) => s + p.amountMinor), 0);
    expect(balances(journal)[BillingAccount.receivable], 6000);
  });

  test('6: commercial, statutory and settlement rates traced apart; '
      'realised FX against the commercial rate', () async {
    final (_, id) = await drafted('USD', 10000);
    await repo.confirmRates(id, fees: manual('USD', 'KES', '129'), at: at);
    await repo.issue(id, on: day);
    // KES 13,050 arrived for USD 100: implied 130.5 (owner default 1).
    final pay = await repo.allocate(
      id,
      on: CalendarDate(2026, 11, 10),
      amountMinor: 10000,
      receivedMinor: 1305000,
      receivedCurrency: 'KES',
      typedSettlementRate: '130.5',
      statutory: RateChoice(
        from: 'USD',
        to: 'KES',
        rateMicros: 130100000,
        source: RateSource.statutory,
        effectiveFrom: CalendarDate(2026, 11, 10),
      ),
      at: at,
    );
    final p = await (db.select(
      db.invoicePayments,
    )..where((r) => r.id.equals(pay))).getSingle();
    final settle = await (db.select(
      db.fxSnapshots,
    )..where((f) => f.id.equals(p.fxSnapshotId!))).getSingle();
    final statutory = await (db.select(
      db.fxSnapshots,
    )..where((f) => f.id.equals(p.statutoryFxSnapshotId!))).getSingle();
    final inv = await (db.select(
      db.invoices,
    )..where((i) => i.id.equals(id))).getSingle();
    final commercial = await (db.select(
      db.fxSnapshots,
    )..where((f) => f.id.equals(inv.fxSnapshotId!))).getSingle();
    expect(
      [commercial, settle, statutory].map((f) => (f.purpose, f.rateMicros)),
      [
        ('fees', 129000000),
        ('settlement', 130500000),
        ('statutory', 130100000),
      ],
    );
    expect(settle.enteredRate, '130.5');
    // 13,050 − 12,900 = KES 150 gain, not the statutory rate's.
    expect(await repo.realisedFx(id), 15000);
  });

  test('separate fee and reimbursement rates', () async {
    final (client, id0) = await drafted('USD', 10000, request: 'a');
    expect(id0, isPositive);
    final e = await repo.addExpense(
      clientId: client,
      supplier: 'Supplier',
      spentOn: CalendarDate(2026, 10, 6),
      amountMinor: 5000,
      currency: 'USD',
      at: at,
    );
    await repo.approveExpense(e, amountMinor: 5000, currency: 'USD');
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: day,
      requestId: 'b',
      at: at,
    );
    await repo.confirmRates(
      id,
      fees: manual('USD', 'KES', '129'),
      reimbursement: manual('USD', 'KES', '130'),
      at: at,
    );
    expect(await repo.referenceAmounts(id), (
      fees: 0,
      reimbursed: 650000,
      total: 650000,
    ));
  });

  test('0-decimal and 3-decimal currencies convert by their digits', () {
    // JPY has no minor unit; KWD has three.
    expect(convertMinor(10000, 'JPY', 'KES', 870000), 870000); // ¥10,000
    expect(convertMinor(150000, 'KES', 'JPY', 1150000), 1725); // KES 1,500
    expect(convertMinor(1000, 'KWD', 'KES', 420000000), 42000); // 1 KWD
    expect(impliedRateMicros(10000, 'JPY', 870000, 'KES'), 870000);
  });

  test('a 0-decimal billing currency and a non-KES home currency', () async {
    // ¥80,000 a day, half a day, shown in UGX (0 digits) as home.
    final (_, id) = await drafted('JPY', 80000, minutes: 240, reference: 'UGX');
    await repo.confirmRates(id, fees: manual('JPY', 'UGX', '24.5'), at: at);
    final inv = await repo.issue(id, on: day);
    expect((inv.feesMinor, inv.referenceCurrency), (40000, 'UGX'));
    expect((await repo.referenceAmounts(id)).fees, 980000);
    await expectLater(
      repo.confirmRates(id, fees: manual('JPY', 'KES', '1'), at: at),
      throwsStateError,
    );
  });

  test('a missing rate blocks issue; no rate is fetched', () async {
    final (_, id) = await drafted('GBP', 40000);
    expect(await repo.suggestedRate(id, on: day), isNull);
    await expectLater(
      repo.issue(id, on: day),
      throwsA(isA<MissingRateError>()),
    );
  });
}

void receivingCurrencies() {
  final at = DateTime.utc(2026, 11, 1, 9);
  final day = CalendarDate(2026, 10, 31);
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late String savedBase;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = ConsultingBillingRepository(db);
    savedBase = BaseCurrency.code;
  });
  tearDown(() async {
    BaseCurrency.code = savedBase;
    await db.close();
  });

  Future<int> issuedEur() async {
    final client = await repo.addClient(name: 'C', at: at);
    await repo.addDayRate(
      clientId: client,
      amountMinor: 10000,
      currency: 'EUR',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, 10, 5),
      minutes: 480,
      task: 'Work',
      at: at,
    );
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: day,
      requestId: 'r',
      at: at,
    );
    await repo.confirmRates(
      id,
      fees: RateChoice.entered(
        from: 'EUR',
        to: BaseCurrency.code,
        text: BaseCurrency.code == 'KES' ? '147' : '0.86',
        effectiveFrom: day,
      ),
      at: at,
    );
    await repo.issue(id, on: day);
    return id;
  }

  test('EUR invoice into a EUR account: no conversion, no FX', () async {
    final id = await issuedEur();
    await repo.allocate(
      id,
      on: CalendarDate(2026, 11, 3),
      amountMinor: 10000,
      receivedCurrency: 'EUR',
      at: at,
    );
    expect((await repo.account(id)).outstandingMinor, 0);
    expect(await repo.realisedFx(id), 0);
    expect(await db.select(db.fxSnapshots).get(), hasLength(1));
  });

  test('EUR invoice into a USD account: settlement rate derived, FX in '
      'the base currency', () async {
    final id = await issuedEur();
    final usd = RateChoice(
      from: 'USD',
      to: 'KES',
      rateMicros: 130000000,
      source: RateSource.manual,
      effectiveFrom: CalendarDate(2026, 11, 3),
    );
    await expectLater(
      repo.allocate(
        id,
        on: CalendarDate(2026, 11, 3),
        amountMinor: 10000,
        receivedMinor: 11500,
        receivedCurrency: 'USD',
        at: at,
      ),
      throwsA(isA<MissingRateError>()),
    );
    await repo.allocate(
      id,
      on: CalendarDate(2026, 11, 3),
      amountMinor: 10000,
      receivedMinor: 11500,
      receivedCurrency: 'USD',
      receivedToBase: usd,
      at: at,
    );
    final settle = (await db.select(db.fxSnapshots).get()).firstWhere(
      (f) => f.purpose == 'settlement',
    );
    expect(
      (settle.fromCurrency, settle.toCurrency, settle.rateMicros),
      ('EUR', 'USD', 1150000),
    );
    // USD 115 × 130 = KES 14,950 vs booked KES 14,700: KES 250 gain.
    expect(await repo.realisedFx(id), 25000);
  });

  test('EUR held, then converted to KES: realised against average cost', () {
    final h = ForeignHolding('EUR', 'KES')
      ..add(10000, 1470000) // EUR 100 at 147
      ..add(10000, 1490000); // EUR 100 at 149: average 148
    expect(h.convert(10000, 1500000), 20000); // sold at 150: +KES 200
    expect((h.amountMinor, h.costMinor), (10000, 1480000));
  });

  test('the same with a non-KES base currency', () async {
    BaseCurrency.code = 'GBP';
    final id = await issuedEur(); // EUR 100 booked at 0.86: GBP 86
    await repo.allocate(
      id,
      on: CalendarDate(2026, 11, 3),
      amountMinor: 10000,
      receivedMinor: 8700,
      receivedCurrency: 'GBP',
      at: at,
    );
    expect(await repo.realisedFx(id), 100);
    final h = ForeignHolding('EUR', 'GBP')..add(10000, 8600);
    expect(h.convert(10000, 8500), -100);
  });
}
