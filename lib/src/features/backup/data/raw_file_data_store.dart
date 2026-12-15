import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../../../data/database/connection.dart';
import '../../../data/database/database_key_store.dart';
import 'local_database_backup.dart';

/// One space's database file read as it lies, without opening it in the
/// app: for a backup when an upgrade could not finish, so the data on the
/// phone (still at its old version) can be taken away.
class RawFileDataStore implements LocalDataStore {
  RawFileDataStore({
    required this.openSpace,
    required this.file,
    required this.keyHex,
  });

  @override
  final String openSpace;
  final File file;
  final String keyHex;

  @override
  Future<List<String>> spaces() async => [openSpace];

  @override
  Future<DatabaseSnapshot> snapshot(
    Directory directory, {
    String? space,
  }) async {
    final out = File(p.join(directory.path, 'snapshot-$openSpace.sqlite'));
    final key = generateDatabaseKey();
    final from = file.path;
    final to = out.path;
    final own = keyHex;
    final version = await Isolate.run(
      () => exportRawDatabase(from: from, keyHex: own, to: to, toKeyHex: key),
    );
    return DatabaseSnapshot(file: out, keyHex: key, schemaVersion: version);
  }

  @override
  Future<void> replaceWith(
    File staged,
    String stagedKeyHex, {
    String? ofSpace,
  }) => throw UnsupportedError('Restore once the app opens its data.');
}

/// Copies the database at [from] (keyed with [keyHex]) into [to] under
/// [toKeyHex], keeping its schema version, and returns that version.
/// Synchronous so it can run in a background isolate.
int exportRawDatabase({
  required String from,
  required String keyHex,
  required String to,
  required String toKeyHex,
}) {
  if (File(to).existsSync()) File(to).deleteSync();
  final db = sqlite3.open(from);
  try {
    applyCipherKey(db, keyHex);
    final version = db.select('PRAGMA user_version').first.values.first! as int;
    db
      ..execute('ATTACH DATABASE ? AS raw_snapshot KEY ?', [to, "x'$toKeyHex'"])
      ..select("SELECT sqlcipher_export('raw_snapshot')")
      ..execute('PRAGMA raw_snapshot.user_version = $version')
      ..execute('DETACH DATABASE raw_snapshot');
    return version;
  } finally {
    db.close();
  }
}
