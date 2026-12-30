// Release gate §5 (docs/audit/migration-verification.md): an upgrade that
// fails part way, a process killed between steps, a full disk, an older
// encrypted backup restored and upgraded, journal duplicates that keep the
// guards out, and invoices from before version 80. Synthetic data only.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/connection.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/database/pre_upgrade_copy.dart';
import 'package:pesaclarity/src/data/database/upgrade_checks.dart';
import 'package:pesaclarity/src/data/database/upgrade_guard.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_guard.dart';
import 'package:pesaclarity/src/domain/consulting/billing/legacy_report.dart';
import 'package:pesaclarity/src/features/backup/data/local_database_backup.dart';
import 'package:pesaclarity/src/features/backup/data/raw_file_data_store.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;

import 'old_schema.dart';

const _key = '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';
const _backupKey =
    'ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100';
const _wrongKey =
    '0f1e2d3c4b5a69788796a5b4c3d2e1f00f1e2d3c4b5a69788796a5b4c3d2e1f0';

/// Fails the step that brings the file to [failAt], as a bug in it would.
class _FailingStep extends UpgradeGuard {
  _FailingStep(this.failAt);
  final int failAt;

  @override
  void atStep(int step) {
    if (step == failAt) throw StateError('injected failure at step $step');
  }
}

/// At step [killAt], copies the file and its journal as they lie on disk,
/// which is what a process killed at that moment leaves, then stops.
class _KilledAt extends UpgradeGuard {
  _KilledAt(this.killAt, this.live, this.crashed);
  final int killAt;
  final File live, crashed;

  @override
  void atStep(int step) {
    if (step != killAt) return;
    for (final side in ['', '-journal', '-wal', '-shm']) {
      final f = File('${live.path}$side');
      if (f.existsSync()) f.copySync('${crashed.path}$side');
    }
    throw StateError('killed');
  }
}

/// Lets the upgrade grow the file by no page at all: SQLite itself then
/// answers SQLITE_FULL, as on a phone with no storage left.
class _FullDisk extends UpgradeGuard {
  @override
  Future<void> beforeUpgrade(AppDatabase db, int from, int to) async {
    await super.beforeUpgrade(db, from, to);
    final pages = await db.customSelect('PRAGMA page_count').getSingle();
    await db.customStatement(
      'PRAGMA max_page_count = ${pages.data.values.single}',
    );
  }
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('migration-verify'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<File> oldFile(int version, {String name = 'old', String? key}) async {
    final file = File('${dir.path}/$name.sqlite');
    final db = AppDatabase(
      NativeDatabase(
        file,
        setup: key == null ? null : (d) => applyCipherKey(d, key),
      ),
    );
    await seedBalances(db);
    await takeBack(db, version);
    await db.close();
    return file;
  }

  /// Every row of the money tables and the version, read without the app.
  Map<String, Object?> rawState(File file, {String? key}) {
    final db = sqlite3.open(file.path);
    try {
      if (key != null) applyCipherKey(db, key);
      return {
        'version': db.select('PRAGMA user_version').single.values.single,
        'integrity': db.select('PRAGMA integrity_check').single.values.single,
        for (final t in ['accounts', 'transactions'])
          t: [for (final r in db.select('SELECT * FROM $t ORDER BY id')) r],
      };
    } finally {
      db.close();
    }
  }

  /// Opens [file] with the app, upgrading it, and checks it ends at the
  /// latest version with the seeded balances.
  Future<void> upgradesCleanly(File file, {String? key}) async {
    List<String>? found;
    final db = AppDatabase(
      NativeDatabase(
        file,
        setup: key == null ? null : (d) => applyCipherKey(d, key),
      ),
      upgradeGuard: UpgradeGuard(onDifferences: (d) => found = d),
    );
    try {
      await db.customSelect('SELECT 1').get();
      expect(found, isNull, reason: '$found');
      expect((await UpgradeFigures.read(db)).balances.values, seededBalances);
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.read<int>('user_version'), AppDatabase.latestSchemaVersion);
    } finally {
      await db.close();
    }
  }

  group('a step that fails rolls the whole upgrade back', () {
    // From version 1 every step runs; these span the old, consulting,
    // ledger and final steps.
    for (final step in [
      2,
      35,
      66,
      71,
      80,
      82,
      85,
      87,
      88,
      89,
      90,
      91,
      92,
      100,
      101,
      102,
      103,
    ]) {
      test('failing at step $step: old version, readable, retried', () async {
        final file = await oldFile(1);
        final before = rawState(file);
        final guard = _FailingStep(step);
        final db = AppDatabase(NativeDatabase(file), upgradeGuard: guard);
        await expectLater(
          db.customSelect('SELECT 1').get(),
          throwsA(isA<StateError>()),
        );
        await db.close();
        expect(guard.failure?.step, step);
        expect(guard.failure?.from, 1);
        expect(guard.failure?.errorType, 'StateError');
        expect(rawState(file), before);
        await upgradesCleanly(file);
      });
    }
  });

  group('a process killed between steps', () {
    for (final (from, step) in [
      (1, 40),
      (70, 79),
      (79, 82),
      (84, 87),
      (99, 101),
      (101, 102),
      (102, 103),
    ]) {
      test('from $from, killed at step $step: the journal undoes it', () async {
        final file = await oldFile(from);
        final before = rawState(file);
        final crashed = File('${dir.path}/crashed.sqlite');
        final db = AppDatabase(
          NativeDatabase(file),
          upgradeGuard: _KilledAt(step, file, crashed),
        );
        await expectLater(db.customSelect('SELECT 1').get(), throwsStateError);
        await db.close();
        // Opening what the kill left rolls the hot journal back.
        expect(rawState(crashed), before);
        await upgradesCleanly(crashed);
      });
    }
  });

  group('no storage left', () {
    test('SQLITE_FULL: named, nothing half written, retried', () async {
      final file = await oldFile(60, key: _key);
      final before = rawState(file, key: _key);
      final guard = _FullDisk();
      // In the background isolate, as on a phone.
      final db = AppDatabase(
        NativeDatabase.createInBackground(
          file,
          setup: (d) => applyCipherKey(d, _key),
        ),
        upgradeGuard: guard,
      );
      await expectLater(db.customSelect('SELECT 1').get(), throwsA(anything));
      await db.close();
      expect(guard.failure?.errorType, UpgradeFailure.storageFull);
      expect(guard.failure!.isStorageFull, isTrue);
      expect(rawState(file, key: _key), before);
      await upgradesCleanly(file, key: _key);
    });

    test('a full disk while copying: no half copy, no upgrade', () async {
      final file = await oldFile(80);
      final copy = PreUpgradeCopy(file);
      // A side file the copy cannot be written over stands for the write
      // that fails.
      File('${file.path}-journal').writeAsBytesSync([1, 2, 3]);
      Directory('${copy.file.path}-journal').createSync();
      await expectLater(
        copy.takeIfUpgrading(stored: 80, code: 87),
        throwsA(isA<FileSystemException>()),
      );
      expect(File('${copy.file.path}.tmp').existsSync(), isFalse);
      expect(copy.exists, isFalse);
    });

    test('no space for a file is named as a full disk', () {
      expect(
        upgradeErrorType(
          const FileSystemException('copy', 'x', OSError('No space', 28)),
        ),
        UpgradeFailure.storageFull,
      );
      expect(
        upgradeErrorType(
          const FileSystemException('copy', 'x', OSError('Denied', 13)),
        ),
        'FileSystemException',
      );
    });
  });

  test('a newer file is refused, never stamped down', () async {
    final file = await oldFile(AppDatabase.latestSchemaVersion);
    final raw = sqlite3.open(file.path)
      ..execute('PRAGMA user_version = ${AppDatabase.latestSchemaVersion + 1}');
    raw.close();
    final before = rawState(file);
    final guard = UpgradeGuard();
    final db = AppDatabase(NativeDatabase(file), upgradeGuard: guard);
    await expectLater(db.customSelect('SELECT 1').get(), throwsStateError);
    await db.close();
    expect(guard.failure?.from, AppDatabase.latestSchemaVersion + 1);
    expect(rawState(file), before);
  });

  group('an encrypted backup made before the upgrade', () {
    for (final version in [1, 50, 79, 86]) {
      test('from version $version: restored, upgraded, same money', () async {
        final live = await oldFile(version, name: 'live', key: _key);
        final staged = '${dir.path}/staged.sqlite';
        expect(
          exportRawDatabase(
            from: live.path,
            keyHex: _key,
            to: staged,
            toKeyHex: _backupKey,
          ),
          version,
        );
        // The phone moves on and upgrades; then the backup is restored.
        await upgradesCleanly(live, key: _key);
        checkAndRekeyDatabase(
          path: staged,
          stagedKeyHex: _backupKey,
          deviceKeyHex: _key,
          maxSchemaVersion: AppDatabase.latestSchemaVersion,
        );
        await swapDatabaseFiles(live: live, staged: File(staged));
        expect(rawState(live, key: _key)['version'], version);
        await upgradesCleanly(live, key: _key);
      });
    }

    test('the wrong key fails safely and changes nothing', () async {
      final live = await oldFile(79, name: 'live', key: _key);
      final staged = '${dir.path}/staged.sqlite';
      exportRawDatabase(
        from: live.path,
        keyHex: _key,
        to: staged,
        toKeyHex: _backupKey,
      );
      final liveBytes = live.readAsBytesSync();
      final stagedBytes = File(staged).readAsBytesSync();
      expect(
        () => checkAndRekeyDatabase(
          path: staged,
          stagedKeyHex: _wrongKey,
          deviceKeyHex: _key,
          maxSchemaVersion: AppDatabase.latestSchemaVersion,
        ),
        throwsA(
          isA<RestoredDataException>().having(
            (e) => e.message,
            'message',
            'The backup data is unreadable.',
          ),
        ),
      );
      expect(live.readAsBytesSync(), liveBytes);
      expect(File(staged).readAsBytesSync(), stagedBytes);
      await upgradesCleanly(live, key: _key);
    });
  });

  group('journal duplicates already on file', () {
    Future<int> entry(AppDatabase db, String? memo, {int? reverses}) async {
      await db.customStatement(
        'INSERT INTO journal_entries (occurred_at, source_kind, source_id, '
        "memo, reverses, recorded_at) VALUES (1767225600, 'consulting', 7, "
        '?, ?, 1767225600)',
        [memo, reverses],
      );
      final id =
          (await db
                  .customSelect('SELECT MAX(id) AS id FROM journal_entries')
                  .getSingle())
              .read<int>('id');
      final sign = reverses == null ? 1 : -1;
      for (final (account, minor) in [
        ('receivable', 150000 * sign),
        ('consultingRevenue', -150000 * sign),
      ]) {
        await db.customStatement(
          'INSERT INTO postings (entry_id, account, amount_minor, currency) '
          "VALUES (?, ?, ?, 'USD')",
          [id, account, minor],
        );
      }
      return id;
    }

    Future<List<Map<String, Object?>>> rows(AppDatabase db, String t) async => [
      for (final r
          in await db.customSelect('SELECT * FROM $t ORDER BY id').get())
        r.data,
    ];

    test(
      'from 81: no guard, no row changed, conflicts in Data health',
      () async {
        final file = File('${dir.path}/dups.sqlite');
        final old = AppDatabase(NativeDatabase(file));
        await seedBalances(old);
        await takeBack(old, 81);
        // Two live entries under the v82 key, and two with no memo under the
        // v85 key.
        final a = await entry(old, 'consulting/7/issue:1/USD');
        final b = await entry(old, 'consulting/7/issue:1/USD');
        final c = await entry(old, null);
        final d = await entry(old, null);
        final entries = await rows(old, 'journal_entries');
        final postings = await rows(old, 'postings');
        await old.close();

        final db = AppDatabase(NativeDatabase(file));
        addTearDown(db.close);
        expect(await rows(db, 'journal_entries'), entries);
        // Every value as it was; version 106 adds functional_minor, null on
        // each posting kept from before.
        final after = await rows(db, 'postings');
        expect([
          for (final r in after) {for (final k in postings.first.keys) k: r[k]},
        ], postings);
        expect(after.map((r) => r['functional_minor']), everyElement(isNull));
        final guards = await db
            .customSelect(
              "SELECT name FROM sqlite_master WHERE name IN (?, 'journal_entries_source')",
              variables: const [Variable(journalGuardTrigger)],
            )
            .get();
        expect(guards, isEmpty, reason: 'neither the v82 nor the v85 guard');
        expect((await UpgradeFigures.read(db)).balances.values, seededBalances);
        // What Data health shows (health-twice, data_health_test).
        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);
        expect(await container.read(journalGuardConflictsProvider.future), [
          a,
          b,
          c,
          d,
        ]);
        expect(await rows(db, 'journal_entries'), entries);
      },
    );
  });

  group('invoices from before version 80', () {
    for (final version in [79, 75]) {
      test('from $version: same totals, all in the legacy report', () async {
        final file = File('${dir.path}/legacy.sqlite');
        final old = AppDatabase(NativeDatabase(file));
        final at = DateTime.utc(2026, 3, 2, 9);
        for (final (number, fees, vat, discount) in [
          ('INV-2026-001', 144000, 23040, 0),
          ('INV-2026-002', 98000, 0, 8000),
        ]) {
          await old
              .into(old.invoices)
              .insert(
                InvoicesCompanion.insert(
                  number: number,
                  client: 'Northwind Sample',
                  issuedOn: at,
                  billBy: 'hours',
                  hoursDetail: 'day',
                  withholding: 'none',
                  feesMinor: fees,
                  feesShownMinor: fees,
                  vatMinor: Value(vat),
                  discountMinor: Value(discount),
                  status: const Value('issued'),
                  createdAt: at,
                ),
              );
        }
        await takeBack(old, version);
        const totals =
            'SELECT number, fees_minor + costs_minor + vat_minor - '
            'discount_minor AS total FROM invoices ORDER BY id';
        final before = [
          for (final r in await old.customSelect(totals).get()) r.data,
        ];
        await old.close();

        final db = AppDatabase(NativeDatabase(file));
        addTearDown(db.close);
        expect([
          for (final r in await db.customSelect(totals).get()) r.data,
        ], before);
        expect(before.map((r) => r['total']), [167040, 90000]);
        final report = await ConsultingBillingRepository(db)
            .legacyReconciliation();
        expect(
          [
            for (final r in report)
              (r.legacy.number, r.legacy.totalMinor, r.status),
          ],
          [
            ('INV-2026-001', 167040, LegacyStatus.legacyOnly),
            ('INV-2026-002', 90000, LegacyStatus.legacyOnly),
          ],
        );
      });
    }
  });
}
