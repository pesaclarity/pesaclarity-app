import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import 'consulting_billing_migration_test.dart' show v80Downgrades;

// Version 80 (doc 18 §13, approved 2026-12-14): additive Books links.
// Transactional, idempotent, nothing dropped or changed; tested from 79.
void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  final at = DateTime.utc(2026, 11, 1, 9);

  /// A version-79 file with an issued EUR invoice (rate 147.34), a
  /// payment and an approved expense, all synthetic.
  Future<(File, int)> v79() async {
    final dir = await Directory.systemTemp.createTemp('pesaclarity_v80');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/old.sqlite');
    final db = AppDatabase(NativeDatabase(file));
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
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: CalendarDate(2026, 10, 31),
      requestId: 'oct',
      at: at,
      reference: 'KES',
    );
    await repo.confirmRates(
      id,
      fees: RateChoice(
        from: 'EUR',
        to: 'KES',
        rateMicros: 147340000,
        source: RateSource.manual,
        effectiveFrom: CalendarDate(2026, 10, 31),
      ),
      at: at,
    );
    await repo.issue(id, on: CalendarDate(2026, 10, 31));
    await repo.recordPayment(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 100000,
    );
    await db.customStatement('PRAGMA foreign_keys = OFF');
    for (final s in v80Downgrades) {
      await db.customStatement(s);
    }
    await db.customStatement('PRAGMA user_version = 79');
    await db.close();
    return (file, id);
  }

  Future<List<Map<String, Object?>>> rows(AppDatabase db, String t) async => [
    for (final r in await db.customSelect('SELECT * FROM $t ORDER BY 1').get())
      r.data,
  ];

  test('from 79: every row kept, new links empty, nothing guessed', () async {
    final (file, id) = await v79();
    // Read the old rows without upgrading.
    final executor = NativeDatabase(file);
    await executor.ensureOpen(_NoUpgrade());
    final oldInvoices = await executor.runSelect(
      'SELECT id, number, fees_minor, fx_snapshot_id, fx_rate_micros, status '
      'FROM invoices',
      [],
    );
    final oldPayments = await executor.runSelect(
      'SELECT * FROM invoice_payments',
      [],
    );
    await executor.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(db.schemaVersion, AppDatabase.latestSchemaVersion);
    final version = await db.customSelect('PRAGMA user_version').getSingle();
    expect(version.read<int>('user_version'), AppDatabase.latestSchemaVersion);
    final inv = await db
        .customSelect(
          'SELECT id, number, fees_minor, fx_snapshot_id, fx_rate_micros, status '
          'FROM invoices',
        )
        .get();
    expect([for (final r in inv) r.data], oldInvoices);
    final pays = await rows(db, 'invoice_payments');
    expect(pays, hasLength(oldPayments.length));
    for (var i = 0; i < pays.length; i++) {
      for (final MapEntry(:key, :value) in oldPayments[i].entries) {
        expect(pays[i][key], value, reason: key);
      }
      expect(pays[i]['request_id'], isNull);
    }
    // Issued before version 80: no accounting snapshot is made up.
    final i = await ConsultingBillingRepository(db).invoice(id);
    expect(i.accountingFxSnapshotId, isNull);
    expect(i.legacySource, isNull);
    expect(i.clientReportedPaidOn, isNull);
    expect(await rows(db, 'client_credits'), isEmpty);
  });

  test('the step runs twice without harm', () async {
    final (file, _) = await v79();
    var db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.customStatement('PRAGMA user_version = 79');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.read<int>('user_version'), AppDatabase.latestSchemaVersion);
    final cols = [
      for (final r
          in await db.customSelect('PRAGMA table_info(invoices)').get())
        r.read<String>('name'),
    ];
    expect(cols.where((c) => c == 'accounting_fx_snapshot_id'), hasLength(1));
  });

  test('a new invoice keeps its accounting rate, fixed at issue', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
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
      minutes: 480,
      task: 'Advisory',
      at: at,
    );
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: CalendarDate(2026, 10, 31),
      requestId: 'oct',
      at: at,
      reference: 'KES',
    );
    await repo.confirmRates(
      id,
      fees: RateChoice(
        from: 'EUR',
        to: 'KES',
        rateMicros: 147340000,
        source: RateSource.manual,
        effectiveFrom: CalendarDate(2026, 10, 31),
      ),
      at: at,
    );
    final issued = await repo.issue(id, on: CalendarDate(2026, 10, 31));
    expect(issued.accountingFxSnapshotId, issued.fxSnapshotId);
    expect(issued.accountingFxSnapshotId, isNotNull);
    await expectLater(
      db.customStatement(
        'UPDATE invoices SET accounting_fx_snapshot_id = NULL WHERE id = ?',
        [id],
      ),
      throwsA(isA<SqliteException>()),
    );
  });

  test('a release of client credit needs approval and a reason', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final client = await ConsultingBillingRepository(db)
        .addClient(name: 'Northwind Sample', defaultCurrency: 'EUR', at: at);
    Future<int> add(
      String kind,
      int amount, {
      String? reason,
      bool ok = false,
    }) => db
        .into(db.clientCredits)
        .insert(
          ClientCreditsCompanion.insert(
            clientId: client,
            currency: 'EUR',
            amountMinor: amount,
            kind: kind,
            onDay: 20261120,
            reason: Value(reason),
            approvedAt: Value(ok ? at : null),
            createdAt: at,
          ),
        );
    await add('overpayment', 5000);
    await expectLater(add('release', -5000), throwsA(isA<SqliteException>()));
    await expectLater(
      add('release', -5000, ok: true),
      throwsA(isA<SqliteException>()),
    );
    await add(
      'release',
      -5000,
      reason: 'Client confirmed in writing',
      ok: true,
    );
    await expectLater(add('gift', 1), throwsA(isA<SqliteException>()));
  });

  test('a new expense defaults to "included, verify"', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final cols = {
      for (final r
          in await db
              .customSelect('PRAGMA table_info(reimbursable_expenses)')
              .get())
        r.read<String>('name'): r.data['dflt_value'],
    };
    expect(cols['statutory_treatment'], "'included_verify'");
    expect(cols['basis'], isNull);
  });
}

class _NoUpgrade extends QueryExecutorUser {
  @override
  int get schemaVersion => 79;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}
