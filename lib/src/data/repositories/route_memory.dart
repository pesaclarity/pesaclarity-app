import 'package:drift/drift.dart';

import '../../domain/spaces/account_ownership.dart'
    show routeByAccount, routeByUser;
import '../database/app_database.dart';
import 'app_settings_repository.dart';

/// Where Personal keeps the routing answers of payments that followed
/// their account's owner to another space.
const routeMemoryKey = 'ownership.routesBefore';

/// Keeps the answer each payment carried (`route_source`, such as a rule's
/// or a line's) when it moves to another space by its account's owner, and
/// gives it back when the payment comes back to Personal, by Undo or a
/// later owner change. A move by owner writes `account` on the moved row,
/// and one that comes back has none, so without this the answer is lost.
class RouteMemory {
  RouteMemory(this._db) : _settings = DriftAppSettingsRepository(_db);

  /// Personal's database.
  final AppDatabase _db;
  final AppSettingsRepository _settings;

  static String? _keyOf(TransactionRecord r) => r.dedupeKey ?? r.messageHash;

  Future<Map<String, Map<String, String>>> _read() async {
    final json = await _settings.readJson(routeMemoryKey);
    return {
      for (final MapEntry(:key, :value) in (json ?? const {}).entries)
        if (value is Map)
          key: {
            for (final MapEntry(key: k, value: v) in value.entries)
              if (k is String && v is String) k: v,
          },
    };
  }

  Future<void> _write(Map<String, Map<String, String>> kept) =>
      _settings.writeJson(routeMemoryKey, {
        for (final MapEntry(:key, :value) in kept.entries)
          if (value.isNotEmpty) key: value,
      });

  /// Keeps the answers of [ids] in Personal before they move: only a rule's
  /// or a line's (a person's choice never moves, and a move by owner is not
  /// an answer).
  Future<void> remember(Iterable<int> ids) async {
    final list = ids.toList();
    if (list.isEmpty) return;
    final kept = await _read();
    var changed = false;
    for (var i = 0; i < list.length; i += 500) {
      final chunk = list.sublist(i, (i + 500).clamp(0, list.length));
      final rows = await (_db.select(
        _db.transactions,
      )..where((t) => t.id.isIn(chunk))).get();
      for (final r in rows) {
        final source = r.routeSource;
        final key = _keyOf(r);
        if (source == null || key == null) continue;
        if (source == routeByAccount || source == routeByUser) continue;
        (kept['${r.accountId}'] ??= {})[key] = source;
        changed = true;
      }
    }
    if (changed) await _write(kept);
  }

  /// Gives each payment back in Personal, with no answer of its own, the
  /// answer it had before it moved, and forgets it. Returns how many.
  Future<int> restore() async {
    final kept = await _read();
    if (kept.isEmpty) return 0;
    var restored = 0;
    for (final MapEntry(key: account, value: answers) in kept.entries) {
      final id = int.tryParse(account);
      if (id == null || answers.isEmpty) continue;
      final rows = await (_db.select(
        _db.transactions,
      )..where((t) => t.accountId.equals(id) & t.routeSource.isNull())).get();
      for (final r in rows) {
        final key = _keyOf(r);
        final source = key == null ? null : answers.remove(key);
        if (source == null) continue;
        await (_db.update(_db.transactions)..where((t) => t.id.equals(r.id)))
            .write(TransactionsCompanion(routeSource: Value(source)));
        restored++;
      }
    }
    if (restored > 0) await _write(kept);
    return restored;
  }
}
