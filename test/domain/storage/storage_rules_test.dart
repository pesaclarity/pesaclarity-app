import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/storage/storage_rules.dart';

void main() {
  final now = DateTime.utc(2026, 12, 14);

  StorageItem item(StorageKind kind, {int days = 0, String? path = '/x'}) =>
      StorageItem(
        kind: kind,
        name: kind.name,
        bytes: 1000,
        path: path,
        modified: now.subtract(Duration(days: days)),
      );

  test('low on space under 1 GB; backups and downloads wait under 500 MB', () {
    expect(isLowOnSpace(999 * 1000 * 1000), isTrue);
    expect(isLowOnSpace(1000 * 1000 * 1000), isFalse);
    expect(isLowOnSpace(null), isFalse);
    expect(shouldPauseForSpace(499 * 1000 * 1000), isTrue);
    expect(shouldPauseForSpace(500 * 1000 * 1000), isFalse);
    expect(shouldPauseForSpace(null), isFalse);
  });

  test('the cache clears itself over 200 MB, only when allowed', () {
    expect(shouldAutoClear(cacheBytes: 200000001, enabled: true), isTrue);
    expect(shouldAutoClear(cacheBytes: 200000000, enabled: true), isFalse);
    expect(shouldAutoClear(cacheBytes: 900000000, enabled: false), isFalse);
  });

  test('clearing touches only the cache, and old exports when asked', () {
    final all = [
      for (final k in StorageKind.values) item(k, days: 40),
      item(StorageKind.exports, days: 5),
    ];
    expect(clearPlan(all, now: now).map((i) => i.kind), [StorageKind.cache]);
    final withExports = clearPlan(all, now: now, oldExports: true);
    expect(withExports.map((i) => i.kind), [
      StorageKind.exports,
      StorageKind.cache,
    ]);
    // Money data, documents (those of unissued invoices too), backups,
    // the pre-update copy and Ask models never.
    for (final kept in [
      StorageKind.moneyData,
      StorageKind.documents,
      StorageKind.backups,
      StorageKind.preUpdateCopy,
      StorageKind.askModel,
    ]) {
      expect(withExports.where((i) => i.kind == kept), isEmpty);
    }
  });

  test('sizes read as a phone shows them', () {
    expect(formatBytes(2310000000), '2.31 GB');
    expect(formatBytes(84000000), '84 MB');
    expect(formatBytes(12000), '12 KB');
  });
}
