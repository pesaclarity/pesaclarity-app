// Upgrade safety (docs/audit/17-upgrade-safety.md): a copy of the file is
// kept before an upgrade and goes after three clean starts; the upgrade
// runs all or nothing. Synthetic data only.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/connection.dart';
import 'package:pesaclarity/src/data/database/pre_upgrade_copy.dart';
import 'package:pesaclarity/src/data/database/upgrade_checks.dart';
import 'package:pesaclarity/src/data/database/upgrade_guard.dart';
import 'package:pesaclarity/src/features/backup/data/raw_file_data_store.dart';
import 'package:sqlite3/sqlite3.dart';

const _key = '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('upgrade-safety'));
  tearDown(() => dir.deleteSync(recursive: true));

  File encryptedAt(int version) {
    final file = File('${dir.path}/live.sqlite');
    final db = sqlite3.open(file.path);
    applyCipherKey(db, _key);
    db
      ..execute('CREATE TABLE rows (n INTEGER)')
      ..execute('INSERT INTO rows VALUES (42)')
      ..execute('PRAGMA user_version = $version')
      ..close();
    return file;
  }

  group('the copy before an upgrade', () {
    test('reads the version through the key', () {
      final file = encryptedAt(70);
      expect(
        PreUpgradeCopy.storedVersion(file.path, (d) => applyCipherKey(d, _key)),
        70,
      );
      expect(PreUpgradeCopy.storedVersion('${dir.path}/none', (_) {}), 0);
    });

    test('is the encrypted file itself, taken only when upgrading', () async {
      final file = encryptedAt(70);
      final copy = PreUpgradeCopy(file);
      expect(await copy.takeIfUpgrading(stored: 79, code: 79), isFalse);
      expect(await copy.takeIfUpgrading(stored: 0, code: 79), isFalse);
      expect(copy.exists, isFalse);
      expect(await copy.takeIfUpgrading(stored: 70, code: 79), isTrue);
      expect(copy.file.readAsBytesSync(), file.readAsBytesSync());
      expect(copy.fromVersion, 70);
      // Still encrypted: unreadable without the key, readable with it.
      final plain = sqlite3.open(copy.file.path);
      expect(() => plain.select('SELECT * FROM rows'), throwsA(anything));
      plain.close();
      final keyed = sqlite3.open(copy.file.path);
      applyCipherKey(keyed, _key);
      expect(keyed.select('SELECT n FROM rows').single['n'], 42);
      keyed.close();
    });

    test('keeps only the latest copy', () async {
      final file = encryptedAt(70);
      final copy = PreUpgradeCopy(file);
      await copy.takeIfUpgrading(stored: 70, code: 78);
      await copy.takeIfUpgrading(stored: 78, code: 79);
      expect(copy.fromVersion, 78);
      expect(
        dir.listSync().where((f) => f.path.contains('.pre-update')),
        hasLength(2), // the copy and what is known of it
      );
    });

    test('goes after three clean starts on the new version', () async {
      final copy = PreUpgradeCopy(encryptedAt(70));
      await copy.takeIfUpgrading(stored: 70, code: 79);
      await copy.openedCleanly(79);
      await copy.openedCleanly(79);
      expect(copy.exists, isTrue);
      await copy.openedCleanly(78); // another version: not counted
      expect(copy.exists, isTrue);
      await copy.openedCleanly(79);
      expect(copy.exists, isFalse);
    });

    test('stays when a check found something', () async {
      final copy = PreUpgradeCopy(encryptedAt(70));
      await copy.takeIfUpgrading(stored: 70, code: 79);
      await copy.openedCleanly(79, keep: true);
      for (var i = 0; i < 5; i++) {
        await copy.openedCleanly(79);
      }
      expect(copy.exists, isTrue);
    });
  });

  group('all or nothing', () {
    /// The current schema taken back to version 78, with a table in the
    /// way of the last step's index.
    Future<File> blockedAt78() async {
      final file = File('${dir.path}/old.sqlite');
      final db = AppDatabase(NativeDatabase(file));
      await db.customStatement('DROP TABLE client_package_defaults');
      await db.customStatement('DROP TABLE invoice_package_items');
      await db.customStatement(
        'CREATE TABLE invoice_package_items_invoice (x INTEGER)',
      );
      await db.customStatement('PRAGMA user_version = 78');
      await db.close();
      return file;
    }

    Future<List<String>> tables(File file) async {
      final db = sqlite3.open(file.path);
      try {
        return [
          for (final r in db.select(
            "SELECT name FROM sqlite_master WHERE type = 'table'",
          ))
            r['name'] as String,
        ];
      } finally {
        db.close();
      }
    }

    test('a failing step rolls the whole upgrade back', () async {
      final file = await blockedAt78();
      UpgradeFailure? seen;
      final guard = UpgradeGuard(onFailure: (f) => seen = f);
      final db = AppDatabase(NativeDatabase(file), upgradeGuard: guard);
      await expectLater(
        db.customSelect('SELECT 1').get(),
        throwsA(isA<SqliteException>()),
      );
      await db.close();
      expect(seen?.from, 78);
      expect(seen?.to, AppDatabase.latestSchemaVersion);
      expect(seen?.step, 79);
      expect(seen?.errorType, 'SqliteException');
      // The table made before the failure is gone again; the version stays.
      expect(
        await tables(file),
        isNot(
          containsAll(['invoice_package_items', 'client_package_defaults']),
        ),
      );
      final raw = sqlite3.open(file.path);
      expect(raw.select('PRAGMA user_version').single.values.first, 78);
      raw.close();
      // No figure of the person's in the report.
      expect(seen!.report, isNot(contains('invoice_package_items')));
    });

    test('once the cause is gone, trying again finishes', () async {
      final file = await blockedAt78();
      final raw = sqlite3.open(file.path)
        ..execute('DROP TABLE invoice_package_items_invoice');
      raw.close();
      var opened = false;
      final db = AppDatabase(
        NativeDatabase(file),
        upgradeGuard: UpgradeGuard(
          onOpened: ({required upgraded}) {
            opened = upgraded;
          },
        ),
      );
      addTearDown(db.close);
      await db.customSelect('SELECT 1').get();
      expect(opened, isTrue);
      expect(await db.select(db.invoicePackageItems).get(), isEmpty);
    });
  });

  test('a backup of the file as it lies keeps its old version', () {
    final file = encryptedAt(70);
    const other =
        'ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100';
    final out = '${dir.path}/snapshot.sqlite';
    expect(
      exportRawDatabase(
        from: file.path,
        keyHex: _key,
        to: out,
        toKeyHex: other,
      ),
      70,
    );
    final db = sqlite3.open(out);
    applyCipherKey(db, other);
    expect(db.select('SELECT n FROM rows').single['n'], 42);
    expect(db.select('PRAGMA user_version').single.values.first, 70);
    db.close();
  });

  group('checks after an upgrade', () {
    Future<AppDatabase> seeded() async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final account = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Sample bank',
              type: AccountType.bank,
              openingDate: DateTime.utc(2026),
            ),
          );
      for (final (amount, dir) in [
        (500000, TransactionDirection.inflow),
        (120000, TransactionDirection.outflow),
      ]) {
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                accountId: account,
                occurredAt: DateTime.utc(2026, 3),
                amountMinor: amount,
                direction: dir,
                source: TransactionSource.manual,
              ),
            );
      }
      return db;
    }

    test(
      'balances, rows and the journal read the same: no difference',
      () async {
        final db = await seeded();
        final before = await UpgradeFigures.read(db);
        expect(before.balances.values.single, 380000);
        expect(before.counts['transactions'], 2);
        expect(before.differences(await UpgradeFigures.read(db)), isEmpty);
      },
    );

    test('a changed balance or a lost row is named, with no amount', () async {
      final db = await seeded();
      final before = await UpgradeFigures.read(db);
      await db.customStatement(
        'DELETE FROM transactions WHERE id = (SELECT max(id) FROM transactions)',
      );
      final found = before.differences(await UpgradeFigures.read(db));
      expect(found, ['balance of account 1', 'rows in transactions']);
      expect(found.join(), isNot(contains('380')));
    });

    test('recategorised income is not a difference', () async {
      final db = await seeded();
      final before = await UpgradeFigures.read(db);
      final cat = await db.select(db.categories).get();
      await db.customStatement(
        'UPDATE transactions SET category_override_id = ${cat.first.id}',
      );
      expect(before.differences(await UpgradeFigures.read(db)), isEmpty);
    });

    test(
      'a clean upgrade finds nothing; the copy then counts starts',
      () async {
        final file = File('${dir.path}/old.sqlite');
        final old = AppDatabase(NativeDatabase(file));
        await old.customStatement('DROP TABLE client_package_defaults');
        await old.customStatement('PRAGMA user_version = 78');
        await old.close();
        List<String>? found;
        final guard = UpgradeGuard(onDifferences: (d) => found = d);
        final db = AppDatabase(NativeDatabase(file), upgradeGuard: guard);
        addTearDown(db.close);
        await db.customSelect('SELECT 1').get();
        expect(found, isNull);
        expect(guard.differences, isEmpty);
        expect(guard.keepCopy, isFalse);
      },
    );
  });
}
