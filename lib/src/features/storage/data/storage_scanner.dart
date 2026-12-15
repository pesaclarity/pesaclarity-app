import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../domain/storage/storage_rules.dart';

/// Reads what the app keeps on the phone, file by file, and clears only
/// what can be made again (mockup 19).
class StorageScanner {
  StorageScanner({required this.support, required this.temp});

  /// App support storage: databases, pre-update copies, Ask models.
  final Directory support;

  /// The app's cache: previews, picked files, shared PDFs, backup work.
  final Directory temp;

  static final _database = RegExp(
    r'^pesaclarity(?:-space-([a-z0-9]{1,32}))?\.sqlite$',
  );

  Future<List<StorageItem>> scan() async => [
    ...await _support(),
    ...await _models(),
    ...await _temp(),
  ];

  Future<List<StorageItem>> _support() async {
    if (!support.existsSync()) return const [];
    final out = <StorageItem>[];
    for (final f in support.listSync().whereType<File>()) {
      final name = p.basename(f.path);
      final db = _database.firstMatch(name);
      if (db != null) {
        out.add(
          StorageItem(
            kind: StorageKind.moneyData,
            name: name,
            bytes: _withSidecars(f.path),
            path: f.path,
            space: db[1] ?? 'personal',
          ),
        );
      } else if (name.endsWith('.sqlite.pre-update')) {
        final of = name.substring(0, name.length - '.pre-update'.length);
        out.add(
          StorageItem(
            kind: StorageKind.preUpdateCopy,
            name: name,
            bytes: _withSidecars(f.path),
            path: f.path,
            space: _database.firstMatch(of)?[1] ?? 'personal',
            modified: f.lastModifiedSync(),
          ),
        );
      }
    }
    return out;
  }

  int _withSidecars(String path) =>
      [path, '$path-wal', '$path-shm', '$path-journal']
          .map(File.new)
          .where((f) => f.existsSync())
          .fold(0, (s, f) => s + f.lengthSync());

  /// One row per model on the phone; a half-fetched one is cache.
  Future<List<StorageItem>> _models() async {
    final dir = Directory(p.join(support.path, 'ask-models'));
    if (!dir.existsSync()) return const [];
    return [
      for (final e in dir.listSync())
        StorageItem(
          kind: e.path.endsWith('.part')
              ? StorageKind.cache
              : StorageKind.askModel,
          name: p.basename(e.path),
          bytes: _size(e),
          path: e.path,
          modified: e.statSync().modified,
        ),
    ];
  }

  Future<List<StorageItem>> _temp() async {
    if (!temp.existsSync()) return const [];
    final out = <StorageItem>[];
    void add(FileSystemEntity e, StorageKind kind) => out.add(
      StorageItem(
        kind: kind,
        name: p.basename(e.path),
        bytes: _size(e),
        path: e.path,
        modified: e.statSync().modified,
      ),
    );
    for (final e in temp.listSync()) {
      final name = p.basename(e.path);
      if (name == 'backup' && e is Directory) {
        for (final b in e.listSync()) {
          // A copy made to share is a backup; the rest is work in passing.
          add(
            b,
            p.basename(b.path) == 'share'
                ? StorageKind.backups
                : StorageKind.cache,
          );
        }
      } else if (e is File && name.toLowerCase().endsWith('.pdf')) {
        add(e, StorageKind.exports);
      } else if (e is Directory && _holdsPdfsOnly(e)) {
        add(e, StorageKind.exports);
      } else {
        add(e, StorageKind.cache);
      }
    }
    return out;
  }

  bool _holdsPdfsOnly(Directory d) {
    final files = d.listSync(recursive: true).whereType<File>().toList();
    return files.isNotEmpty &&
        files.every((f) => f.path.toLowerCase().endsWith('.pdf'));
  }

  int _size(FileSystemEntity e) {
    if (e is File) return e.lengthSync();
    if (e is Directory) {
      return e
          .listSync(recursive: true)
          .whereType<File>()
          .fold(0, (s, f) => s + f.lengthSync());
    }
    return 0;
  }

  /// Deletes [plan]'s files, only those inside the app's cache and only
  /// cache or exports; anything else is refused. Returns the bytes freed.
  Future<int> clear(Iterable<StorageItem> plan) async {
    var freed = 0;
    for (final i in plan) {
      final path = i.path;
      if (path == null ||
          !(i.kind == StorageKind.cache || i.kind == StorageKind.exports) ||
          !_inside(path)) {
        throw ArgumentError.value(i.name, 'item', 'not re-creatable');
      }
      final type = FileSystemEntity.typeSync(path);
      if (type == FileSystemEntityType.notFound) continue;
      await (type == FileSystemEntityType.directory
              ? Directory(path)
              : File(path))
          .delete(recursive: true);
      freed += i.bytes;
    }
    return freed;
  }

  /// In the cache, or a half-fetched model.
  bool _inside(String path) {
    final full = p.normalize(p.absolute(path));
    return p.isWithin(p.normalize(p.absolute(temp.path)), full) ||
        (full.endsWith('.part') &&
            p.isWithin(p.join(support.path, 'ask-models'), full));
  }
}
