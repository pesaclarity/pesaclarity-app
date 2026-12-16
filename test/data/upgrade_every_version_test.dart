// Upgrades from every shipped schema version (1 to the one before the
// latest) to the latest, with the checks the app runs after an upgrade
// (docs/audit/17-upgrade-safety.md): every account's balance, the rows in
// the main tables and the journal's total read the same before and after,
// the file is sound and it ends at the latest version.
//
// No schema dumps of old releases are kept, so each fixture is the current
// schema with synthetic records, taken back where the tests know how
// (the steps from version 66 and the consulting steps 71–80 and the ledger steps 81 and 82 are dropped, version 83's Begging category and version 84's KES tax columns, version 85's guard back to v82's, version 86's tax obligation amendments, version 87's engagement projects, acknowledgement and certificate columns, version 88's vendors version 89's import tables, version 90's work times, version 91's category controls and version 92's intelligence tables)
// and stamped with the old version. Every upgrade step is written to run
// on what is already there, so this replays every step from each version.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/upgrade_checks.dart';
import 'package:pesaclarity/src/data/database/upgrade_guard.dart';

import 'old_schema.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('every-version'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<File> fixture(int version) async {
    final file = File('${dir.path}/v$version.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    await seedBalances(db);
    await takeBack(db, version);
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
      expect((await UpgradeFigures.read(db)).balances.values, seededBalances);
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
