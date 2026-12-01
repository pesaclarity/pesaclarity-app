import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/app_database.dart';
import '../database/database_providers.dart';

/// One item skipped: its key, when, and how the Skipped list names it.
typedef SkippedItem = ({
  String key,
  DateTime skippedAt,
  String title,
  String detail,
});

/// The key of transaction [id] in the skipped list.
String skippedTransactionKey(int id) => 'transaction:$id';

/// The key of message to check [id] in the skipped list.
String skippedMessageKey(int id) => 'message:$id';

/// The key of a thing in Things to sort, such as `check-in:2026-11-29`.
String skippedThingKey(String name) => 'thing:$name';

/// What the person skipped. Skipping leaves an item in totals and
/// Activity; it only leaves the lists that ask about it.
abstract interface class SkippedItemsRepository {
  /// Every item skipped, newest first, as it changes.
  Stream<List<SkippedItem>> watchAll();

  /// Skips [items], keeping the first time each was skipped.
  Future<void> skip(
    Iterable<({String key, String title, String detail})> items, {
    required DateTime at,
  });

  /// Brings [keys] back to be sorted.
  Future<void> unskip(Iterable<String> keys);
}

class DriftSkippedItemsRepository implements SkippedItemsRepository {
  DriftSkippedItemsRepository(this._db);

  final AppDatabase _db;

  @override
  Stream<List<SkippedItem>> watchAll() =>
      (_db.select(
        _db.skippedItems,
      )..orderBy([(s) => OrderingTerm.desc(s.skippedAt)])).watch().map(
        (rows) => [
          for (final r in rows)
            (
              key: r.key,
              skippedAt: r.skippedAt,
              title: r.title,
              detail: r.detail,
            ),
        ],
      );

  @override
  Future<void> skip(
    Iterable<({String key, String title, String detail})> items, {
    required DateTime at,
  }) => _db.batch((b) {
    b.insertAll(_db.skippedItems, [
      for (final i in items)
        SkippedItemsCompanion.insert(
          key: i.key,
          skippedAt: at,
          title: i.title,
          detail: Value(i.detail),
        ),
    ], mode: InsertMode.insertOrIgnore);
  });

  @override
  Future<void> unskip(Iterable<String> keys) async {
    final list = keys.toList();
    if (list.isEmpty) return;
    await (_db.delete(_db.skippedItems)..where((s) => s.key.isIn(list))).go();
  }
}

final skippedItemsRepositoryProvider = Provider<SkippedItemsRepository>(
  (ref) => DriftSkippedItemsRepository(ref.watch(appDatabaseProvider)),
);
