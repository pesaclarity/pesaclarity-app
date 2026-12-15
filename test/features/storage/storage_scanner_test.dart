import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/storage/storage_rules.dart';
import 'package:pesaclarity/src/features/storage/data/storage_scanner.dart';

void main() {
  late Directory root;
  late StorageScanner scanner;

  void write(String path, int bytes, {DateTime? at}) {
    final f = File('${root.path}/$path')..createSync(recursive: true);
    f.writeAsBytesSync(List.filled(bytes, 1));
    if (at != null) f.setLastModifiedSync(at);
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('storage');
    scanner = StorageScanner(
      support: Directory('${root.path}/support'),
      temp: Directory('${root.path}/temp'),
    );
    write('support/pesaclarity.sqlite', 400);
    write('support/pesaclarity.sqlite-wal', 20);
    write('support/pesaclarity-space-shop.sqlite', 300);
    write('support/pesaclarity.sqlite.pre-update', 380);
    write('support/ask-models/ask-small.gguf', 600);
    write('support/ask-models/ask-compact.gguf.part', 50);
    write('temp/backup/share/b.pcbackup', 70);
    write('temp/backup/picked/p.pdf', 10);
    write('temp/INV-2026-047.pdf', 30, at: DateTime(2026, 1, 2));
    write('temp/previews/thumb.png', 40);
  });
  tearDown(() => root.deleteSync(recursive: true));

  Map<StorageKind, int> bytesByKind(List<StorageItem> items) => {
    for (final k in StorageKind.values)
      k: totalBytes(items.where((i) => i.kind == k)),
  };

  test('one row per space database and per model on the phone', () async {
    final items = await scanner.scan();
    final dbs = items.where((i) => i.kind == StorageKind.moneyData).toList();
    expect(
      {for (final d in dbs) d.space: d.bytes},
      {'personal': 420, 'shop': 300},
    );
    expect(
      items.where((i) => i.kind == StorageKind.askModel).map((i) => i.name),
      ['ask-small.gguf'],
    );
    final by = bytesByKind(items);
    expect(by[StorageKind.preUpdateCopy], 380);
    expect(by[StorageKind.backups], 70);
    expect(by[StorageKind.exports], 30);
    // Picked files, previews and a half-fetched model are cache.
    expect(by[StorageKind.cache], 10 + 40 + 50);
  });

  test('clearing frees only re-creatable files', () async {
    final items = await scanner.scan();
    final freed = await scanner.clear(
      clearPlan(items, now: DateTime(2026, 12, 14), oldExports: true),
    );
    expect(freed, 100 + 30);
    final after = bytesByKind(await scanner.scan());
    expect(after[StorageKind.cache], 0);
    expect(after[StorageKind.exports], 0);
    expect(after[StorageKind.moneyData], 720);
    expect(after[StorageKind.preUpdateCopy], 380);
    expect(after[StorageKind.askModel], 600);
    expect(after[StorageKind.backups], 70);
  });

  test('anything else handed to clear is refused', () async {
    final db = (await scanner.scan()).firstWhere(
      (i) => i.kind == StorageKind.moneyData,
    );
    await expectLater(scanner.clear([db]), throwsArgumentError);
    const outside = StorageItem(
      kind: StorageKind.cache,
      name: 'x',
      bytes: 1,
      path: '/etc/hosts',
    );
    await expectLater(scanner.clear([outside]), throwsArgumentError);
    expect(
      File('${root.path}/support/pesaclarity.sqlite').existsSync(),
      isTrue,
    );
  });
}
