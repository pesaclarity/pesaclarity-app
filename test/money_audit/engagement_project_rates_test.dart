// Version 87 (doc 15 §A.7): a project of an engagement bills at its own
// rate when it has one, otherwise at the engagement's. Entries keep the
// rate as a snapshot, so invoices made before (and their totals) never
// change. Synthetic data: Northwind Sample at EUR 60.00 a day, project
// Reporting at EUR 70.00 a day, Advisory on the engagement rate.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/consulting_clients_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../data/schema_v87_migration_test.dart' show v87Downgrades;

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  final at = DateTime.utc(2026, 10, 1, 9);

  Future<({int client, int legacyInvoice})> legacy(AppDatabase db) async {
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
    for (final (d, m) in [(1, 480), (2, 240), (5, 600)]) {
      await repo.logTime(
        clientId: client,
        date: CalendarDate(2026, 9, d),
        minutes: m,
        task: 'Advisory',
        at: at,
      );
    }
    final inv = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 9, 1),
      to: CalendarDate(2026, 9, 30),
      requestId: 'september',
      at: at,
      reference: 'KES',
    );
    await repo.confirmRates(
      inv,
      fees: RateChoice(
        from: 'EUR',
        to: 'KES',
        rateMicros: 147340000,
        source: RateSource.manual,
        effectiveFrom: CalendarDate(2026, 9, 30),
      ),
      at: at,
    );
    await repo.issue(inv, on: CalendarDate(2026, 9, 30));
    return (client: client, legacyInvoice: inv);
  }

  Future<Map<String, Object?>> invoiceRow(AppDatabase db, int id) async =>
      (await db
              .customSelect(
                'SELECT * FROM invoices WHERE id = ?',
                variables: [Variable(id)],
              )
              .getSingle())
          .data;

  Future<List<Map<String, Object?>>> lines(AppDatabase db, int id) async => [
    for (final r
        in await db
            .customSelect(
              'SELECT * FROM invoice_lines WHERE invoice_id = ? ORDER BY id',
              variables: [Variable(id)],
            )
            .get())
      r.data,
  ];

  test('the project rate when set, else the engagement rate; the earlier '
      'invoice keeps its total', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final (:client, :legacyInvoice) = await legacy(db);
    final before = await invoiceRow(db, legacyInvoice);
    final beforeLines = await lines(db, legacyInvoice);
    // 1 + 0.5 + 1.25 days at EUR 60.00.
    expect(before['fees_minor'], 16500);

    final clients = ConsultingClientsRepository(db);
    final engagement = await clients.createEngagement(
      clientId: client,
      name: 'Q4 advisory',
      currency: 'EUR',
      quoteMinor: 480000,
      dueDays: 15,
      unit: 'day',
      rateMinor: 6000,
      effectiveFromKey: 20261001,
      at: at,
      projects: const [
        (name: 'Advisory', rateMinor: null),
        (name: 'Reporting', rateMinor: 7000),
      ],
    );
    final projects = await clients.projectsOf(engagement);
    expect(
      [for (final p in projects) (p.name, p.rateMinor)],
      [('Advisory', null), ('Reporting', 7000)],
    );
    final repo = ConsultingBillingRepository(db);
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, 10, 5),
      minutes: 480,
      task: 'Monthly report',
      engagementProjectId: projects[1].id,
      at: at,
    );
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, 10, 6),
      minutes: 240,
      task: 'Call',
      engagementProjectId: projects[0].id,
      at: at,
    );
    final entries = await (db.select(
      db.hourEntries,
    )..where((h) => h.engagementProjectId.isNotNull())).get();
    expect([for (final e in entries) e.rateSnapshotMinor], [7000, 6000]);
    expect([for (final e in entries) e.engagementId], [engagement, engagement]);

    final october = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: CalendarDate(2026, 10, 31),
      requestId: 'october',
      at: at,
    );
    // 1 day at EUR 70.00 + 0.5 day at EUR 60.00.
    expect((await invoiceRow(db, october))['fees_minor'], 10000);
    // The September invoice is as it was.
    expect(await invoiceRow(db, legacyInvoice), before);
    expect(await lines(db, legacyInvoice), beforeLines);
  });

  test('an hourly engagement prices its projects by the hour', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final (:client, legacyInvoice: _) = await legacy(db);
    final clients = ConsultingClientsRepository(db);
    final engagement = await clients.createEngagement(
      clientId: client,
      name: 'Hourly support',
      currency: 'EUR',
      quoteMinor: 0,
      dueDays: 15,
      unit: 'hour',
      rateMinor: 1000,
      effectiveFromKey: 20261001,
      at: at,
      projects: const [
        (name: 'Support', rateMinor: null),
        (name: 'Training', rateMinor: 1500),
      ],
    );
    final p = await clients.projectsOf(engagement);
    final repo = ConsultingBillingRepository(db);
    for (final project in p) {
      await repo.logTime(
        clientId: client,
        date: CalendarDate(2026, 10, 7),
        minutes: 90,
        task: project.name,
        engagementProjectId: project.id,
        at: at,
      );
    }
    final inv = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: CalendarDate(2026, 10, 31),
      requestId: 'october-hourly',
      at: at,
    );
    // 1.5 h at EUR 10.00 + 1.5 h at EUR 15.00.
    expect((await invoiceRow(db, inv))['fees_minor'], 3750);
  });

  test('a project needs a rate above 0 when it has its own', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final (:client, legacyInvoice: _) = await legacy(db);
    expect(
      () => ConsultingClientsRepository(db).createEngagement(
        clientId: client,
        name: 'Bad',
        currency: 'EUR',
        quoteMinor: 0,
        dueDays: 15,
        unit: 'day',
        rateMinor: 6000,
        effectiveFromKey: 20261001,
        at: at,
        projects: const [(name: 'Zero', rateMinor: 0)],
      ),
      throwsArgumentError,
    );
    expect(await db.select(db.engagements).get(), isEmpty);
  });

  test(
    'a version-86 file keeps its invoices and entries as they were',
    () async {
      final dir = Directory.systemTemp.createTempSync('v87-rates');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/old.sqlite');
      var db = AppDatabase(NativeDatabase(file));
      final (client: _, :legacyInvoice) = await legacy(db);
      for (final s in v87Downgrades) {
        await db.customStatement(s);
      }
      final before = await invoiceRow(db, legacyInvoice);
      final beforeLines = await lines(db, legacyInvoice);
      final entries = [
        for (final r
            in await db.customSelect('SELECT * FROM hour_entries').get())
          r.data,
      ];
      await db.customStatement('PRAGMA user_version = 86');
      await db.close();

      db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await invoiceRow(db, legacyInvoice), before);
      expect(await lines(db, legacyInvoice), beforeLines);
      final after = [
        for (final r
            in await db.customSelect('SELECT * FROM hour_entries').get())
          {...r.data}..remove('engagement_project_id'),
      ];
      expect(after, entries);
      expect(
        (await db.select(db.hourEntries).get()).map(
          (h) => h.engagementProjectId,
        ),
        everyElement(isNull),
      );
    },
  );
}
