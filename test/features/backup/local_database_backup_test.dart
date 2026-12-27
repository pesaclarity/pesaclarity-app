import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/connection.dart';
import 'package:pesaclarity/src/data/database/database_key_store.dart';
import 'package:pesaclarity/src/data/database/upgrade_guard.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/features/backup/data/local_database_backup.dart';
import 'package:pesaclarity/src/features/home/application/reported_issues_provider.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  late Directory dir;
  late int schema;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('local_db_backup_test');
  });
  tearDown(() => dir.delete(recursive: true));

  Future<(File, String)> exportSample() async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    schema = db.schemaVersion;
    await db.customStatement(
      'INSERT INTO accounts (name, type, currency, opening_date) '
      "VALUES ('John M-Pesa', 'mpesa', 'KES', 0)",
    );
    final file = File(p.join(dir.path, 'snapshot.sqlite'));
    final key = await exportDatabase(db, file);
    return (file, key);
  }

  test('exports an encrypted, re-keyable copy', () async {
    final (file, key) = await exportSample();
    expect(file.existsSync(), isTrue);

    // Unreadable without its key.
    final plain = sqlite3.open(file.path);
    expect(
      () => plain.select('SELECT * FROM sqlite_master'),
      throwsA(anything),
    );
    plain.close();

    final deviceKey = generateDatabaseKey();
    checkAndRekeyDatabase(
      path: file.path,
      stagedKeyHex: key,
      deviceKeyHex: deviceKey,
      maxSchemaVersion: schema,
    );

    final reopened = sqlite3.open(file.path);
    addTearDown(reopened.close);
    applyCipherKey(reopened, deviceKey);
    expect(
      reopened.select('SELECT name FROM accounts').map((r) => r['name']),
      contains('John M-Pesa'),
    );
    expect(reopened.select('PRAGMA user_version').first.values.first, schema);
  });

  test(
    'reported issues travel with the encrypted backup (doc 10 §2)',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await DriftAppSettingsRepository(db).writeJson(reportedIssuesKey, {
        'issues': [
          {'id': 'synthetic-1', 'subject': 'moneyOut'},
        ],
      });
      final file = File(p.join(dir.path, 'issues.sqlite'));
      final key = await exportDatabase(db, file);
      final deviceKey = generateDatabaseKey();
      checkAndRekeyDatabase(
        path: file.path,
        stagedKeyHex: key,
        deviceKeyHex: deviceKey,
        maxSchemaVersion: db.schemaVersion,
      );
      final reopened = sqlite3.open(file.path);
      addTearDown(reopened.close);
      applyCipherKey(reopened, deviceKey);
      final rows = reopened.select('SELECT * FROM app_settings WHERE key = ?', [
        reportedIssuesKey,
      ]);
      expect(rows, hasLength(1));
      expect(rows.first.values.join(), contains('synthetic-1'));
    },
  );

  test('leaves Ask conversations out of the copy', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.customStatement(
      'INSERT INTO ask_conversations (title, created_at, updated_at) '
      "VALUES ('Food spending', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO ask_messages (conversation_id, role, body, created_at) '
      "VALUES (1, 'person', 'How much on food?', 0)",
    );
    await db.customStatement(
      'INSERT INTO ask_shortcuts (word, entity_kind, entity_key, created_at) '
      "VALUES ('john', 'payee', 'p:1', 0)",
    );
    final file = File(p.join(dir.path, 'ask.sqlite'));
    final key = await exportDatabase(db, file);
    final copy = sqlite3.open(file.path);
    addTearDown(copy.close);
    applyCipherKey(copy, key);
    for (final t in ['ask_conversations', 'ask_messages', 'ask_shortcuts']) {
      expect(copy.select('SELECT * FROM $t'), isEmpty, reason: t);
    }
    // Still on the phone.
    final kept = await db.customSelect('SELECT * FROM ask_messages').get();
    expect(kept, hasLength(1));
  });

  test('refuses a backup from a newer schema', () async {
    final (file, key) = await exportSample();
    expect(
      () => checkAndRekeyDatabase(
        path: file.path,
        stagedKeyHex: key,
        deviceKeyHex: generateDatabaseKey(),
        maxSchemaVersion: schema - 1,
      ),
      throwsA(isA<RestoredDataException>()),
    );
  });

  test('refuses a file opened with the wrong key', () async {
    final (file, _) = await exportSample();
    expect(
      () => checkAndRekeyDatabase(
        path: file.path,
        stagedKeyHex: generateDatabaseKey(),
        deviceKeyHex: generateDatabaseKey(),
        maxSchemaVersion: schema,
      ),
      throwsA(isA<RestoredDataException>()),
    );
  });

  group('swapDatabaseFiles', () {
    // Audit DS-1, as the approved plan (doc 22) sets it: the old file is
    // kept for undo. It was deleted before.
    test('puts the staged file in place and keeps the old one', () async {
      final live = File(p.join(dir.path, 'live.sqlite'))
        ..writeAsStringSync('old');
      final staged = File(p.join(dir.path, 'staged.sqlite'))
        ..writeAsStringSync('new');
      await swapDatabaseFiles(live: live, staged: staged);
      expect(live.readAsStringSync(), 'new');
      expect(staged.existsSync(), isFalse);
      expect(File('${live.path}.before-restore').readAsStringSync(), 'old');
      expect(dir.listSync(), hasLength(2));
    });

    test('keeps the current file if the swap fails', () async {
      final live = File(p.join(dir.path, 'live.sqlite'))
        ..writeAsStringSync('old');
      final missing = File(p.join(dir.path, 'missing.sqlite'));
      await expectLater(
        swapDatabaseFiles(live: live, staged: missing),
        throwsA(isA<FileSystemException>()),
      );
      expect(live.readAsStringSync(), 'old');
      expect(dir.listSync(), hasLength(1));
    });
  });

  // Audit DS-1: a backup that cannot be brought up to date leaves the live
  // file byte for byte as it was; a good restore keeps the old file.
  group('restoreDatabaseFile', () {
    /// An exported backup, rekeyed to [deviceKey], on the schema before
    /// this app's.
    Future<File> olderBackup(String deviceKey) async {
      final (file, key) = await exportSample();
      checkAndRekeyDatabase(
        path: file.path,
        stagedKeyHex: key,
        deviceKeyHex: deviceKey,
        maxSchemaVersion: schema,
      );
      final db = sqlite3.open(file.path);
      applyCipherKey(db, deviceKey);
      db
        ..execute('PRAGMA user_version = ${schema - 1}')
        ..close();
      return file;
    }

    test('an upgrade that fails changes nothing', () async {
      final deviceKey = generateDatabaseKey();
      final staged = await olderBackup(deviceKey);
      final live = File(p.join(dir.path, 'live.sqlite'))
        ..writeAsBytesSync([1, 2, 3, 4, 5]);
      final before = live.readAsBytesSync();
      var swapped = false;
      await expectLater(
        restoreDatabaseFile(
          live: live,
          staged: staged,
          keyHex: deviceKey,
          beforeSwap: () async => swapped = true,
          guard: _FailingGuard(),
        ),
        throwsA(isA<RestoredDataException>()),
      );
      expect(swapped, isFalse);
      expect(live.readAsBytesSync(), before);
      expect(File('${live.path}.before-restore').existsSync(), isFalse);
    });

    test('a good restore swaps in the upgraded file and keeps the old '
        'one', () async {
      final deviceKey = generateDatabaseKey();
      final (staged, key) = await exportSample();
      checkAndRekeyDatabase(
        path: staged.path,
        stagedKeyHex: key,
        deviceKeyHex: deviceKey,
        maxSchemaVersion: schema,
      );
      final live = File(p.join(dir.path, 'live.sqlite'))
        ..writeAsBytesSync([1, 2, 3, 4, 5]);
      await restoreDatabaseFile(live: live, staged: staged, keyHex: deviceKey);
      expect(File('${live.path}.before-restore').readAsBytesSync(), [
        1,
        2,
        3,
        4,
        5,
      ]);
      final db = sqlite3.open(live.path);
      addTearDown(db.close);
      applyCipherKey(db, deviceKey);
      expect(db.select('PRAGMA user_version').first.values.first, schema);
      expect(
        db.select('SELECT name FROM accounts').map((r) => r['name']),
        contains('John M-Pesa'),
      );
    });
  });
}

/// Fails the upgrade before its first step.
class _FailingGuard extends UpgradeGuard {
  @override
  Future<void> beforeUpgrade(AppDatabase db, int from, int to) =>
      Future.error(StateError('injected'));
}
