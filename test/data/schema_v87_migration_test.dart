// Version 87 (doc 15 §A.7, approved by the owner 2026-12-15): engagement
// projects with an optional own rate, the hour entry's engagement project,
// the KRA acknowledgement on obligations (copied from the `tax.filed.<id>`
// setting, which is kept) and the withholding certificate's KES amount.
// All additive and nullable; no existing value changes. Synthetic data.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/upgrade_checks.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/tax_filing_repository.dart';
import 'package:pesaclarity/src/data/repositories/tax_obligations_repository.dart';
import 'package:pesaclarity/src/domain/tax/tax_obligations.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

/// Takes a current file back to version 86.
const v87Downgrades = [
  'DROP TABLE IF EXISTS engagement_projects',
  'ALTER TABLE hour_entries DROP COLUMN engagement_project_id',
  'ALTER TABLE tax_obligations DROP COLUMN kra_acknowledgement',
  'ALTER TABLE invoice_payments DROP COLUMN certificate_base_minor',
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v87'));
  tearDown(() => dir.deleteSync(recursive: true));

  final at = DateTime.utc(2026, 11, 20);

  Future<int> keep(TaxObligationsRepository repo, String period) => repo.record(
    kind: ObligationKind.tot,
    period: period,
    dueOn: CalendarDate(2026, 10, 20),
    amountMinor: 300000,
    packVersion: '3',
    at: at,
  );

  Future<Map<String, Object?>> row(AppDatabase db, int id) async =>
      (await db
              .customSelect(
                'SELECT * FROM tax_obligations WHERE id = ?',
                variables: [Variable(id)],
              )
              .getSingle())
          .data;

  test('a version-86 file keeps every value and gains the '
      'acknowledgements from the settings, which stay', () async {
    final file = File('${dir.path}/old.sqlite');
    var db = AppDatabase(NativeDatabase(file));
    final account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026),
          ),
        );
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: DateTime.utc(2026, 11, 2),
            amountMinor: 1250000,
            direction: TransactionDirection.inflow,
            source: TransactionSource.manual,
          ),
        );
    final repo = TaxObligationsRepository(db);
    final withAck = await keep(repo, '2026-07');
    final noAck = await keep(repo, '2026-08');
    final blank = await keep(repo, '2026-09');
    final broken = await keep(repo, '2026-10');
    final none = await keep(repo, '2026-11');
    final filing = TaxFilingRepository(
      db,
      repo,
      DriftAppSettingsRepository(db),
    );
    await filing.markFiled(
      withAck,
      DateTime.utc(2026, 8, 12),
      acknowledgement: ' KRA202608123 ',
    );
    await filing.markFiled(noAck, DateTime.utc(2026, 9, 12));
    await filing.undoFiled(noAck, DateTime.utc(2026, 9, 13));
    await db
        .into(db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: 'tax.filed.$blank',
            value: jsonEncode({'acknowledgement': '   '}),
          ),
        );
    await db
        .into(db.appSettings)
        .insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: 'tax.filed.$broken',
            value: 'not json',
          ),
        );
    for (final s in v87Downgrades) {
      await db.customStatement(s);
    }
    final balances = (await UpgradeFigures.read(db)).balances;
    final before = {
      for (final id in [withAck, noAck, blank, broken, none])
        id: await row(db, id),
    };
    final settings = await db.select(db.appSettings).get();
    await db.customStatement('PRAGMA user_version = 86');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect((await UpgradeFigures.read(db)).balances, balances);
    for (final MapEntry(:key, :value) in before.entries) {
      final now = {...await row(db, key)};
      final ack = now.remove('kra_acknowledgement');
      expect(now, value, reason: 'obligation $key');
      expect(ack, key == withAck ? 'KRA202608123' : null, reason: '$key');
    }
    // The settings are kept until the migration is verified.
    expect(await db.select(db.appSettings).get(), settings);
    final read = TaxFilingRepository(
      db,
      TaxObligationsRepository(db),
      DriftAppSettingsRepository(db),
    );
    expect((await read.details(withAck)).acknowledgement, 'KRA202608123');
    expect((await read.details(noAck)).acknowledgement, isNull);
    expect(await db.select(db.engagementProjects).get(), isEmpty);
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.data.values.single, AppDatabase.latestSchemaVersion);
  });

  test('running the copy twice changes nothing more', () async {
    final file = File('${dir.path}/twice.sqlite');
    var db = AppDatabase(NativeDatabase(file));
    final repo = TaxObligationsRepository(db);
    final id = await keep(repo, '2026-07');
    await TaxFilingRepository(
      db,
      repo,
      DriftAppSettingsRepository(db),
    ).markFiled(id, at, acknowledgement: 'KRA1');
    await db.customStatement('PRAGMA user_version = 86');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    final first = await row(db, id);
    await db.customStatement('PRAGMA user_version = 86');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await row(db, id), first);
    expect(first['kra_acknowledgement'], 'KRA1');
  });

  test('marking filed keeps the acknowledgement in the column', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaxObligationsRepository(db);
    final id = await keep(repo, '2026-07');
    final filing = TaxFilingRepository(
      db,
      repo,
      DriftAppSettingsRepository(db),
    );
    await filing.markFiled(id, at, acknowledgement: 'KRA9');
    expect((await row(db, id))['kra_acknowledgement'], 'KRA9');
    expect((await filing.details(id)).acknowledgement, 'KRA9');
    await filing.markFiled(id, at);
    expect((await row(db, id))['kra_acknowledgement'], isNull);
  });
}
