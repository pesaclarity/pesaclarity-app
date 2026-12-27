import 'dart:io';
import 'dart:isolate';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../../../data/database/app_database.dart';
import '../../../data/database/connection.dart';
import '../../../data/database/database_key_store.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/database/space_databases.dart';
import '../../../data/database/upgrade_guard.dart';
import '../../../domain/spaces/space.dart';
import '../domain/restored_data_exception.dart';

export '../domain/restored_data_exception.dart';

/// A consistent copy of the database, encrypted with its own random key.
final class DatabaseSnapshot {
  const DatabaseSnapshot({
    required this.file,
    required this.keyHex,
    required this.schemaVersion,
  });

  final File file;
  final String keyHex;
  final int schemaVersion;
}

/// The app's data as backups see it: snapshot it, or replace it.
abstract interface class LocalDataStore {
  /// The open space, which a share copy and a restore are for.
  String get openSpace;

  /// Every space on this phone, Personal first; each is backed up.
  Future<List<String>> spaces();

  /// Writes a snapshot of [space]'s data (the open space when null) into
  /// [directory].
  Future<DatabaseSnapshot> snapshot(Directory directory, {String? space});

  /// Checks [staged] (keyed with [stagedKeyHex]) and, only if it is sound
  /// and a copy of the open space, makes it the open space's data. The
  /// current data stays in place if any step fails.
  ///
  /// [ofSpace] is the space the copy was made of; one of another space is
  /// refused. A file made before backups named their space has none: then
  /// a copy of Personal is refused in any other space and the other way
  /// round, which the copy's own kind tells.
  Future<void> replaceWith(File staged, String stagedKeyHex, {String? ofSpace});
}

/// Copies [db] into [file] with `sqlcipher_export`, under a fresh random key.
///
/// The copy is taken in one statement, so it is consistent even while the
/// app keeps writing. Ask's conversations and shortcuts are left out.
Future<String> exportDatabase(AppDatabase db, File file) async {
  final key = generateDatabaseKey();
  if (file.existsSync()) await file.delete();
  await db.customStatement('ATTACH DATABASE ? AS backup_snapshot KEY ?', [
    file.path,
    "x'$key'",
  ]);
  try {
    await db.customSelect("SELECT sqlcipher_export('backup_snapshot')").get();
    // Ask conversations stay on this phone: the copy keeps the tables, empty.
    for (final table in db.askTables) {
      await db.customStatement(
        'DELETE FROM backup_snapshot.${table.actualTableName}',
      );
    }
    await db.customStatement(
      'PRAGMA backup_snapshot.user_version = ${db.schemaVersion}',
    );
  } finally {
    await db.customStatement('DETACH DATABASE backup_snapshot');
  }
  return key;
}

/// Why a backup of one space cannot replace another.
const anotherSpaceMessage =
    'This backup is of another space. Open that space, then restore it '
    'there.';

/// Opens [path] with [stagedKeyHex], checks it is a sound Pesa Clarity
/// database no newer than [maxSchemaVersion], then re-keys it to [deviceKeyHex].
///
/// With [personal], it must also be a copy of Personal (true) or of another
/// space (false), as its own `space.kind` setting says.
///
/// Synchronous so it can run in a background isolate.
void checkAndRekeyDatabase({
  required String path,
  required String stagedKeyHex,
  required String deviceKeyHex,
  required int maxSchemaVersion,
  bool? personal,
}) {
  final db = sqlite3.open(path);
  try {
    applyCipherKey(db, stagedKeyHex);
    final List<Object?> integrity;
    try {
      integrity = [
        for (final row in db.select('PRAGMA integrity_check')) row.values.first,
      ];
    } on SqliteException {
      throw const RestoredDataException('The backup data is unreadable.');
    }
    if (integrity.length != 1 || integrity.single != 'ok') {
      throw const RestoredDataException('The backup data is damaged.');
    }
    final version = db.select('PRAGMA user_version').first.values.first! as int;
    if (version < 1) {
      throw const RestoredDataException(
        'This file does not hold Pesa Clarity data.',
      );
    }
    if (version > maxSchemaVersion) {
      throw const RestoredDataException(
        'This backup comes from a newer Pesa Clarity. Update the app, then '
        'restore it.',
      );
    }
    final tables = db.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'transactions'",
    );
    if (tables.isEmpty) {
      throw const RestoredDataException(
        'This file does not hold Pesa Clarity data.',
      );
    }
    if (personal != null) {
      // Older files may have no settings table: they are all Personal's.
      final hasSettings = db
          .select(
            "SELECT 1 FROM sqlite_master WHERE type = 'table' "
            "AND name = 'app_settings'",
          )
          .isNotEmpty;
      final kind = hasSettings
          ? db.select("SELECT value FROM app_settings WHERE key = 'space.kind'")
          : const <Row>[];
      final isPersonal =
          kind.isEmpty || kind.first.values.first == '"personal"';
      if (isPersonal != personal) {
        throw const RestoredDataException(anotherSpaceMessage);
      }
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(deviceKeyHex)) {
      throw ArgumentError('Device key must be 64 lowercase hex characters');
    }
    db.execute("PRAGMA rekey = \"x'$deviceKeyHex'\"");
  } finally {
    db.close();
  }
}

/// Writes [settings] over the same keys in the database at [path] (keyed
/// with [keyHex]), and removes those of [keys] that [settings] lacks, so
/// they read as they did before the file was restored.
///
/// Synchronous so it can run in a background isolate.
void keepSettings({
  required String path,
  required String keyHex,
  required Set<String> keys,
  required Map<String, String> settings,
}) {
  final db = sqlite3.open(path);
  try {
    applyCipherKey(db, keyHex);
    final hasSettings = db
        .select(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' "
          "AND name = 'app_settings'",
        )
        .isNotEmpty;
    // A file from before the settings table, long before spaces: there is
    // nothing of theirs to keep in it.
    if (!hasSettings) return;
    db.execute('BEGIN');
    for (final key in keys) {
      db.execute('DELETE FROM app_settings WHERE key = ?', [key]);
      final value = settings[key];
      if (value != null) {
        db.execute('INSERT INTO app_settings (key, value) VALUES (?, ?)', [
          key,
          value,
        ]);
      }
    }
    db.execute('COMMIT');
  } finally {
    db.close();
  }
}

/// Brings [staged] (keyed with [keyHex]) up to this app's schema, then
/// moves it into [live]'s place (audit DS-1). The upgrade runs before the
/// live file is touched: a backup that cannot be upgraded leaves the live
/// file as it was and throws [RestoredDataException]. [beforeSwap] runs once
/// the upgrade worked, to close the live file and carry settings over.
/// After the swap the old file is kept beside the new one for undo
/// ([swapDatabaseFiles]). [guard] watches the upgrade (tests inject a
/// failure through it).
Future<void> restoreDatabaseFile({
  required File live,
  required File staged,
  required String keyHex,
  Future<void> Function()? beforeSwap,
  UpgradeGuard? guard,
}) async {
  final db = AppDatabase(
    NativeDatabase.createInBackground(staged, setup: _keyed(keyHex)),
    upgradeGuard: guard,
  );
  try {
    // The first query opens the file, which runs its upgrade.
    await db.customSelect('SELECT 1').get();
  } on Object {
    throw const RestoredDataException(
      'This backup could not be brought up to date. Nothing was changed.',
    );
  } finally {
    await db.close();
  }
  await beforeSwap?.call();
  await swapDatabaseFiles(live: live, staged: staged);
}

/// [checkAndRekeyDatabase] in a background isolate. Top level, so the
/// closure sent holds only these values, not the restore's lock.
Future<void> _checkAndRekeyAside(
  String path, {
  required String stagedKeyHex,
  required String deviceKeyHex,
  required int maxSchemaVersion,
  required bool? personal,
}) => Isolate.run(
  () => checkAndRekeyDatabase(
    path: path,
    stagedKeyHex: stagedKeyHex,
    deviceKeyHex: deviceKeyHex,
    maxSchemaVersion: maxSchemaVersion,
    personal: personal,
  ),
);

/// [keepSettings] in a background isolate. Top level, so the closure sent
/// holds only these values, not the restore's lock.
Future<void> _keepSettingsAside(
  String path,
  String keyHex,
  Map<String, String> settings,
) => Isolate.run(
  () => keepSettings(
    path: path,
    keyHex: keyHex,
    keys: everySpaceSettingKeys,
    settings: settings,
  ),
);

/// Made here so the closure sent to the database isolate holds only the
/// key.
void Function(Database) _keyed(String hexKey) =>
    (db) => applyCipherKey(db, hexKey);

/// Moves [staged] into [live]'s place, putting the old file back if the move
/// fails. The old file is kept as `.before-restore` beside the new one, so
/// a restore can be undone (audit DS-1); the next restore replaces it.
Future<void> swapDatabaseFiles({
  required File live,
  required File staged,
}) async {
  const sidecars = ['-journal', '-wal', '-shm'];
  final aside = '${live.path}.before-restore';
  final moved = <String, String>{};
  try {
    for (final suffix in ['', ...sidecars]) {
      final file = File('${live.path}$suffix');
      if (file.existsSync()) {
        final target = '$aside$suffix';
        if (File(target).existsSync()) await File(target).delete();
        await file.rename(target);
        moved[file.path] = target;
      }
    }
    await staged.rename(live.path);
  } on Object {
    for (final MapEntry(key: original, value: target) in moved.entries) {
      if (File(original).existsSync()) await File(original).delete();
      await File(target).rename(original);
    }
    rethrow;
  }
}

/// [LocalDataStore] for the SQLCipher database the app runs on.
class SqlCipherLocalDataStore implements LocalDataStore {
  SqlCipherLocalDataStore(this._ref);

  final Ref _ref;

  @override
  String get openSpace => _ref.read(activeSpaceIdProvider);

  @override
  Future<List<String>> spaces() async => [
    for (final s in await _ref.read(spaceDatabasesProvider).listed()) s.id,
  ];

  @override
  Future<DatabaseSnapshot> snapshot(
    Directory directory, {
    String? space,
  }) async {
    final id = space ?? openSpace;
    // A space that is not open is opened just for the copy, and only when
    // it is on the list.
    final (db, close) = await _ref.read(spaceDatabasesProvider).open(id);
    try {
      final file = File(p.join(directory.path, 'snapshot-$id.sqlite'));
      final key = await exportDatabase(db, file);
      return DatabaseSnapshot(
        file: file,
        keyHex: key,
        schemaVersion: db.schemaVersion,
      );
    } finally {
      if (close) await db.close();
    }
  }

  @override
  Future<void> replaceWith(
    File staged,
    String stagedKeyHex, {
    String? ofSpace,
  }) async {
    final open = _ref.read(activeSpaceIdProvider);
    if (ofSpace != null && ofSpace != open) {
      throw const RestoredDataException(anotherSpaceMessage);
    }
    final personal = ofSpace == null ? open == personalSpaceId : null;
    final deviceKey = await _ref
        .read(databaseKeyStoreProvider)
        .readOrCreateKey();
    final current = _ref.read(appDatabaseProvider);
    final maxSchema = current.schemaVersion;
    final path = staged.path;
    await _checkAndRekeyAside(
      path,
      stagedKeyHex: stagedKeyHex,
      deviceKeyHex: deviceKey,
      maxSchemaVersion: maxSchema,
      personal: personal,
    );

    final lock = _ref.read(databaseFileLockProvider);
    final spaceId = _ref.read(activeSpaceIdProvider);
    void Function()? release;
    try {
      await restoreDatabaseFile(
        live: await databaseFile(spaceId),
        staged: staged,
        keyHex: deviceKey,
        beforeSwap: () async {
          release = lock.hold();
          // Restoring Personal's records must not change which spaces exist:
          // its settings about every space stay as they are now.
          final Map<String, String>? everySpace = spaceId == personalSpaceId
              ? {
                  for (final row in await (current.select(
                    current.appSettings,
                  )..where((s) => s.key.isIn(everySpaceSettingKeys))).get())
                    row.key: row.value,
                }
              : null;
          _ref.invalidate(
            spaceId == personalSpaceId
                ? personalDatabaseProvider
                : appDatabaseProvider,
          );
          await lock.close(current);
          if (everySpace != null) {
            await _keepSettingsAside(path, deviceKey, everySpace);
          }
        },
      );
    } finally {
      release?.call();
    }
  }
}
