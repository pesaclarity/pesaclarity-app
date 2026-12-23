import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';

import 'interest_screens_migration_test.dart' as v66;
import 'links_and_foundations_schema_test.dart' show v101Downgrades;

// Versions 71–80 (consulting billing and Books links, doc 15 §B, §C, §F): each step is
// transactional, idempotent and additive. Existing consulting rows keep
// every value; clients are made from exact trimmed names only.
void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  const t = 1793000000; // seconds, a day in late 2026
  final seed = [
    'INSERT INTO contracts (client, currency, pricing, rate_minor, part_day, '
        "invoice_every, created_at) VALUES ('Acme Ltd', 'EUR', 'day', 6000, "
        "'prorate', 'month', $t)",
    'INSERT INTO engagements (client, name, currency, quote_minor, '
        "created_at) VALUES ('Beta Co', 'Website', 'KES', 5000000, $t)",
    'INSERT INTO hour_entries (client, what, day, minutes, created_at) '
        "VALUES ('Acme Ltd ', 'Review', $t, 480, $t)",
    'INSERT INTO hour_entries (client, what, day, minutes, created_at) '
        "VALUES ('ACME LTD', 'Call', $t, 60, $t)",
    'INSERT INTO hour_entries (client, what, day, minutes, created_at) '
        "VALUES ('', 'Admin', $t, 30, $t)",
    for (final (client, fees) in [
      ('Acme Ltd', 100000),
      ('Acme Ltd ', 50000),
      ('ACME LTD', 7000),
      ('Beta Co', 20000),
    ])
      'INSERT INTO invoices (number, client, issued_on, bill_by, '
          'hours_detail, withholding, fees_minor, fees_shown_minor, '
          "created_at) VALUES ('INV-0001', '$client', $t, 'hours', 'total', "
          "'none', $fees, $fees, $t)",
    'INSERT INTO withheld_taxes (person, amount_minor, at) VALUES '
        "('Acme Ltd', 5000, $t)",
  ];

  Future<File> oldFile(int version) async {
    final dir = await Directory.systemTemp.createTemp('pesaclarity_v71');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/old.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    for (final s in seed) {
      await db.customStatement(s);
    }
    await db.customStatement('PRAGMA foreign_keys = OFF');
    for (final s in [
      ...v101Downgrades,
      ...downgrades,
      if (version < 70) ...v66.downgrades(version),
    ]) {
      await db.customStatement(s);
    }
    await db.customStatement('PRAGMA user_version = $version');
    await db.close();
    return file;
  }

  Future<Map<String, int>> totalsByOldName(AppDatabase db) async => {
    for (final r
        in await db
            .customSelect(
              'SELECT trim(client) AS c, sum(fees_minor) AS s FROM invoices '
              'GROUP BY trim(client)',
            )
            .get())
      r.read<String>('c'): r.read<int>('s'),
  };

  Future<Map<String, int>> totalsByClient(AppDatabase db) async => {
    for (final r
        in await db
            .customSelect(
              'SELECT c.name AS c, sum(i.fees_minor) AS s FROM invoices i '
              'JOIN clients c ON c.id = i.client_id GROUP BY c.id',
            )
            .get())
      r.read<String>('c'): r.read<int>('s'),
  };

  for (final version in [70, 60]) {
    test(
      'from version $version: clients by exact trimmed name, rows kept',
      () async {
        final db = AppDatabase(NativeDatabase(await oldFile(version)));
        addTearDown(db.close);
        final userVersion = await db
            .customSelect('PRAGMA user_version')
            .getSingle()
            .then((r) => r.read<int>('user_version'));
        expect(userVersion, AppDatabase.latestSchemaVersion);
        final clients = await db.select(db.clients).get();
        // "Acme Ltd" and "Acme Ltd " are one; "ACME LTD" stays apart.
        expect(clients.map((c) => c.name).toSet(), {
          'Acme Ltd',
          'ACME LTD',
          'Beta Co',
        });
        final hours = await (db.select(
          db.hourEntries,
        )..orderBy([(h) => OrderingTerm.asc(h.id)])).get();
        expect(hours.map((h) => h.client), ['Acme Ltd ', 'ACME LTD', '']);
        expect(
          hours[0].clientId,
          clients.firstWhere((c) => c.name == 'Acme Ltd').id,
        );
        expect(hours[2].clientId, isNull);
        final invoices = await db.select(db.invoices).get();
        expect(invoices.every((i) => i.clientId != null), isTrue);
        expect(invoices.every((i) => i.status == 'issued'), isTrue);
        // Older numbers are kept as issued, even repeated.
        expect(invoices.map((i) => i.number).toSet(), {'INV-0001'});
        expect(await totalsByClient(db), await totalsByOldName(db));
        expect((await db.select(db.contracts).getSingle()).clientId, isNotNull);
        expect(
          (await db.select(db.engagements).getSingle()).clientId,
          isNotNull,
        );
        // The withholding credit's client is open (doc 15 §B.6).
        expect(
          (await db.select(db.withheldTaxes).getSingle()).clientId,
          isNull,
        );
        for (final table in [
          'billing_rates',
          'reimbursable_expenses',
          'fx_snapshots',
          'invoice_write_offs',
          'credit_notes',
          'client_receipts',
          'etims_documents',
          'invoice_package_items',
        ]) {
          final n = await db
              .customSelect('SELECT count(*) AS n FROM $table')
              .getSingle();
          expect(n.read<int>('n'), 0, reason: table);
        }
        await checkGuards(db);
      },
    );
  }

  test('running the upgrade twice changes nothing', () async {
    final file = await oldFile(70);
    final db = AppDatabase(NativeDatabase(file));
    final clients = await db.select(db.clients).get();
    final invoices = await db.select(db.invoices).get();
    await db.customStatement('PRAGMA user_version = 70');
    await db.close();
    final again = AppDatabase(NativeDatabase(file));
    addTearDown(again.close);
    expect(await again.select(again.clients).get(), clients);
    expect(await again.select(again.invoices).get(), invoices);
  });

  test('a new database has the same guards', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await checkGuards(db);
  });
}

/// Takes a current database back to what version 70 kept.
final downgrades = [
  ...v80Downgrades,
  'DROP TRIGGER IF EXISTS billing_rates_used_update',
  'DROP TRIGGER IF EXISTS hour_entries_billed_once',
  'DROP TRIGGER IF EXISTS hour_entries_settled_not_billed',
  'DROP INDEX invoices_request',
  'DROP INDEX invoices_series',
  'DROP INDEX invoices_series_number',
  'DROP TABLE client_package_defaults',
  'DROP TABLE invoice_package_items',
  'DROP TABLE etims_documents',
  'DROP TABLE client_receipt_entries',
  'DROP TABLE client_receipts',
  'DROP TABLE credit_note_lines',
  'DROP TABLE credit_notes',
  'DROP TABLE invoice_write_offs',
  'DROP TABLE expense_allocations',
  'DROP TABLE reimbursable_expenses',
  'DROP TABLE invoice_series',
  'ALTER TABLE invoice_payments DROP COLUMN kind',
  'ALTER TABLE invoice_payments DROP COLUMN reverses_id',
  'ALTER TABLE invoice_payments DROP COLUMN reason',
  'ALTER TABLE invoice_payments DROP COLUMN fx_snapshot_id',
  'ALTER TABLE invoice_payments DROP COLUMN statutory_fx_snapshot_id',
  'DROP TABLE preferred_fx_rates',
  'ALTER TABLE withheld_taxes DROP COLUMN invoice_payment_id',
  'ALTER TABLE withheld_taxes DROP COLUMN client_id',
  for (final c in [
    'client_id',
    'contract_id',
    'engagement_id',
    'task',
    'timer_started_at',
    'approved_at',
    'rate_id',
    'rate_snapshot_minor',
    'rate_currency',
    'rate_unit',
    'minutes_per_day_snapshot',
  ])
    'ALTER TABLE hour_entries DROP COLUMN $c',
  for (final c in [
    'client_id',
    'status',
    'request_id',
    'service_from',
    'service_to',
    'reference_currency',
    'fx_rate_micros',
    'fx_source',
    'fx_date',
    'fx_snapshot_id',
    'reimbursement_fx_snapshot_id',
    'series_year',
    'series_number',
  ])
    'ALTER TABLE invoices DROP COLUMN $c',
  for (final c in ['minutes', 'minutes_per_day', 'rate_minor', 'rate_currency'])
    'ALTER TABLE invoice_lines DROP COLUMN $c',
  'ALTER TABLE contract_projects DROP COLUMN client_id',
  'ALTER TABLE contracts DROP COLUMN client_id',
  'ALTER TABLE engagements DROP COLUMN client_id',
  'DROP TABLE billing_rates',
  'DROP TABLE fx_snapshots',
  'DROP TABLE client_merge_moves',
  'DROP TABLE client_merges',
  'DROP INDEX clients_kra_pin',
  'DROP INDEX clients_name',
  'DROP TABLE clients',
];

/// The guards the database keeps for billing.
Future<void> checkGuards(AppDatabase db) async {
  final now = DateTime(2026, 12, 14);
  final client = await db
      .into(db.clients)
      .insert(ClientsCompanion.insert(name: 'Guard Client', createdAt: now));
  // A KRA PIN is checked for shape and is unique.
  await expectLater(
    db.customStatement(
      "UPDATE clients SET kra_pin = 'not-a-pin' WHERE id = $client",
    ),
    throwsA(anything),
  );
  final rate = await db
      .into(db.billingRates)
      .insert(
        BillingRatesCompanion.insert(
          clientId: Value(client),
          unit: 'day',
          amountMinor: 6000,
          currency: 'EUR',
          effectiveFrom: 20261001,
          createdAt: now,
        ),
      );
  final entry = await db
      .into(db.hourEntries)
      .insert(
        HourEntriesCompanion.insert(
          client: 'Guard Client',
          what: 'Work',
          day: now,
          minutes: 480,
          createdAt: now,
          clientId: Value(client),
          rateId: Value(rate),
        ),
      );
  // A rate in use is never edited in place.
  await expectLater(
    db.customStatement(
      'UPDATE billing_rates SET amount_minor = 7000 WHERE id = $rate',
    ),
    throwsA(anything),
  );
  // Series numbers and request ids are unique.
  Future<int> invoice(String number, {int? seq, String? request}) => db
      .into(db.invoices)
      .insert(
        InvoicesCompanion.insert(
          number: number,
          client: 'Guard Client',
          issuedOn: now,
          billBy: 'hours',
          hoursDetail: 'total',
          withholding: 'none',
          feesMinor: 1,
          feesShownMinor: 1,
          createdAt: now,
          seriesYear: Value(seq == null ? null : 2026),
          seriesNumber: Value(seq),
          requestId: Value(request),
        ),
      );
  final first = await invoice('INV-2026-001', seq: 1, request: 'r1');
  await expectLater(invoice('INV-2026-001', seq: 2), throwsA(anything));
  await expectLater(invoice('INV-2026-002', seq: 1), throwsA(anything));
  await expectLater(invoice('X', request: 'r1'), throwsA(anything));
  // An entry is billed once only.
  await db.customStatement(
    'UPDATE hour_entries SET invoice_id = $first WHERE id = $entry',
  );
  final second = await invoice('INV-2026-002', seq: 2);
  await expectLater(
    db.customStatement(
      'UPDATE hour_entries SET invoice_id = $second WHERE id = $entry',
    ),
    throwsA(anything),
  );
}

/// Takes a current database back to version 79 (doc 18 §13 links).
final v80Downgrades = [
  'DROP TRIGGER IF EXISTS invoices_accounting_rate_fixed',
  'DROP INDEX IF EXISTS invoice_payments_transaction',
  'DROP INDEX IF EXISTS invoice_payments_reverses',
  'DROP INDEX IF EXISTS invoice_payments_request',
  'DROP TABLE client_credits',
  'ALTER TABLE invoice_payments DROP COLUMN request_id',
  for (final c in [
    'accounting_fx_snapshot_id',
    'legacy_source',
    'duplicate_of_id',
    'duplicate_resolution',
    'client_reported_paid_on',
    'client_reported_note',
  ])
    'ALTER TABLE invoices DROP COLUMN $c',
  for (final c in ['basis', 'transaction_id', 'statutory_treatment'])
    'ALTER TABLE reimbursable_expenses DROP COLUMN $c',
];
