import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// A copy of a database file taken just before the app upgrades it to a
/// newer schema (docs/audit/17-upgrade-safety.md).
///
/// The copy is the file itself, byte for byte, so it stays encrypted with
/// the same key as the database. Only the latest copy is kept. It goes
/// after [keepStarts] starts on the new version that open cleanly, unless
/// a check after the upgrade found something to look at: then it stays
/// until the person restores or removes it.
class PreUpgradeCopy {
  PreUpgradeCopy(this.live, {this.keepStarts = 3});

  /// The database file the copy is of.
  final File live;
  final int keepStarts;

  File get file => File('${live.path}.pre-update');
  File get _about => File('${live.path}.pre-update.json');

  /// Whether a copy is kept.
  bool get exists => file.existsSync();

  /// The schema version [path] is at, read with [setup] (which applies the
  /// key); 0 for a new or unreadable file. Synchronous: it runs before the
  /// database opens.
  static int storedVersion(String path, void Function(Database) setup) {
    if (!File(path).existsSync()) return 0;
    final db = sqlite3.open(path);
    try {
      setup(db);
      return db.select('PRAGMA user_version').first.values.first! as int;
    } on Object {
      return 0;
    } finally {
      db.close();
    }
  }

  /// Copies the file when it is at [stored] and the app is at [code], a
  /// newer version. Replaces any earlier copy.
  Future<bool> takeIfUpgrading({required int stored, required int code}) async {
    if (stored <= 0 || stored >= code || !live.existsSync()) return false;
    final tmp = File('${file.path}.tmp');
    try {
      await live.copy(tmp.path);
      for (final suffix in ['-wal', '-journal']) {
        final side = File('${live.path}$suffix');
        if (side.existsSync() && side.lengthSync() > 0) {
          await side.copy('${file.path}$suffix');
        } else if (File('${file.path}$suffix').existsSync()) {
          await File('${file.path}$suffix').delete();
        }
      }
    } on Object {
      // A full disk, say: the half-written copy goes so it holds no space,
      // and the database itself was never touched.
      if (tmp.existsSync()) await tmp.delete();
      rethrow;
    }
    await tmp.rename(file.path);
    await _write({'from': stored, 'to': code, 'starts': 0, 'keep': false});
    return true;
  }

  /// What is known of the copy: the versions it is between, clean starts
  /// counted and whether it is to be kept; null when there is none.
  Map<String, Object?>? get about {
    if (!exists) return null;
    try {
      final json = jsonDecode(_about.readAsStringSync());
      return json is Map<String, Object?> ? json : null;
    } on Object {
      return null;
    }
  }

  /// The version the copy was taken at; null when unknown.
  int? get fromVersion => about?['from'] as int?;

  /// A start at [version] opened cleanly. With [keep] (a check found a
  /// difference), the copy stays; otherwise it goes after [keepStarts].
  Future<void> openedCleanly(int version, {bool keep = false}) async {
    final a = about;
    if (a == null || a['to'] != version) return;
    if (keep || a['keep'] == true) {
      await _write({...a, 'keep': true});
      return;
    }
    final starts = ((a['starts'] as int?) ?? 0) + 1;
    if (starts >= keepStarts) {
      await discard();
    } else {
      await _write({...a, 'starts': starts});
    }
  }

  /// Removes the copy.
  Future<void> discard() async {
    for (final f in [
      file,
      _about,
      File('${file.path}-wal'),
      File('${file.path}-journal'),
    ]) {
      if (f.existsSync()) await f.delete();
    }
  }

  Future<void> _write(Map<String, Object?> json) =>
      _about.writeAsString(jsonEncode(json), flush: true);
}
