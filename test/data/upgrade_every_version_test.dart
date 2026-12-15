// Upgrades from every shipped schema version (1 to the one before the
// latest) to the latest, with the checks the app runs after an upgrade
// (docs/audit/17-upgrade-safety.md): every account's balance, the rows in
// the main tables and the journal's total read the same before and after,
// the file is sound and it ends at the latest version.
//
// No schema dumps of old releases are kept, so each fixture is the current
// schema with synthetic records, taken back where the tests know how
// (the steps from version 66 and the consulting steps 71–80 and the ledger steps 81 and 82 are dropped, version 83's Begging category and version 84's KES tax columns, version 85's guard back to v82's, version 86's tax obligation amendments, and version 87's engagement projects, acknowledgement and certificate columns)
// and stamped with the old version. Every upgrade step is written to run
// on what is already there, so this replays every step from each version.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/upgrade_checks.dart';
import 'package:pesaclarity/src/data/database/upgrade_guard.dart';

import 'begging_seed_migration_test.dart' as begging;
import 'consulting_billing_migration_test.dart' as consulting;
import 'interest_screens_migration_test.dart' as v66;
import 'journal_guard_migration_test.dart' as guard;
import 'ledger_controls_migration_test.dart' as ledger;
import 'null_memo_guard_migration_test.dart' as v85;
import 'schema_v87_migration_test.dart' as v87;
import 'tax_kes_columns_migration_test.dart' as kes;
import 'tax_obligation_amendments_test.dart' as v86;

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('every-version'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> seed(AppDatabase db) async {
    final bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026),
          ),
        );
    final cash = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Cash',
            type: AccountType.cash,
            openingDate: DateTime.utc(2026),
          ),
        );
    var day = 1;
    for (final (account, amount, dir) in [
      (bank, 8000000, TransactionDirection.inflow),
      (bank, 250000, TransactionDirection.outflow),
      (bank, 1200000, TransactionDirection.outflow),
      (cash, 30000, TransactionDirection.inflow),
      (cash, 4500, TransactionDirection.outflow),
    ]) {
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: account,
              occurredAt: DateTime.utc(2026, 2, day++),
              amountMinor: amount,
              direction: dir,
              source: TransactionSource.manual,
            ),
          );
    }
  }

  Future<File> fixture(int version) async {
    final file = File('${dir.path}/v$version.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    await seed(db);
    await db.customStatement('PRAGMA foreign_keys = OFF');
    if (version < 4) {
      // Triggers came long after; later steps make them again.
      for (final r
          in await db
              .customSelect(
                "SELECT name FROM sqlite_master WHERE type = 'trigger'",
              )
              .get()) {
        await db.customStatement('DROP TRIGGER ${r.read<String>('name')}');
      }
    }
    for (final s in [
      if (version < 87) ...v87.v87Downgrades,
      if (version < 86) ...v86.v86Downgrades,
      if (version < 85) ...v85.v85Downgrades,
      if (version < 84) ...kes.v84Downgrades,
      if (version < 83) ...begging.v83Downgrades,
      if (version < 82) ...guard.v82Downgrades,
      if (version < 81) ...ledger.v81Downgrades,
      if (version < 71) ...consulting.downgrades,
      if (version >= 71 && version < 80) ...consulting.v80Downgrades,
      if (version < 70) ...v66.downgrades(version),
      // Versions 2 and 4 added these columns outright.
      if (version < 4) ...[
        'DROP INDEX transactions_counterparty',
        'ALTER TABLE transactions DROP COLUMN counterparty_kind',
        'ALTER TABLE transactions DROP COLUMN counterparty_value',
        'DROP INDEX IF EXISTS categories_key',
        'ALTER TABLE categories DROP COLUMN key',
      ],
      if (version < 2) ...[
        'ALTER TABLE transactions DROP COLUMN kind',
        'ALTER TABLE transactions DROP COLUMN fee_minor',
      ],
    ]) {
      await db.customStatement(s);
    }
    await db.customStatement('PRAGMA user_version = $version');
    await db.close();
    return file;
  }

  for (var version = 1; version < AppDatabase.latestSchemaVersion; version++) {
    test('from version $version to the latest', () async {
      final file = await fixture(version);
      List<String>? found;
      UpgradeFailure? failed;
      final db = AppDatabase(
        NativeDatabase(file),
        upgradeGuard: UpgradeGuard(
          onDifferences: (d) => found = d,
          onFailure: (f) => failed = f,
        ),
      );
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();
      expect(failed, isNull);
      expect(found, isNull, reason: '$found');
      // The same money as was put in, account by account.
      expect((await UpgradeFigures.read(db)).balances.values, [6550000, 25500]);
      final version0 = await db.customSelect('PRAGMA user_version').getSingle();
      expect(
        version0.read<int>('user_version'),
        AppDatabase.latestSchemaVersion,
      );
      final ok = await db.customSelect('PRAGMA integrity_check').getSingle();
      expect(ok.data.values.single, 'ok');
    });
  }
}
