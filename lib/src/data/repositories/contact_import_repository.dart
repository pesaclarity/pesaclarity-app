import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/consulting/contact_import.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'consulting_clients_repository.dart' show mergedTables;

/// The columns an import may write, by target.
const _columns = {
  ImportTarget.clients: [
    'name',
    'kra_pin',
    'email',
    'phone',
    'address',
    'default_currency',
    'default_due_days',
    'notes',
  ],
  ImportTarget.vendors: [
    'name',
    'kind',
    'kra_pin',
    'email',
    'phone',
    'website',
    'default_currency',
    'notes',
  ],
};

/// Imports clients or vendors (version 89, doc 07 V2). Each space has its
/// own database, so an import only ever touches the open space. A commit
/// is one transaction; an undo puts every merged field back and removes
/// added records (archiving one that has been used since).
class ContactImportRepository {
  ContactImportRepository(this._db);

  final AppDatabase _db;

  static String _table(ImportTarget t) => t.name;

  /// Records the import could match, with their current values.
  Future<List<ExistingContact>> existing(ImportTarget target) async {
    final cols = _columns[target]!;
    final rows = await _db
        .customSelect(
          'SELECT id, ${cols.join(', ')} FROM ${_table(target)} '
          'WHERE archived_at IS NULL',
        )
        .get();
    return [
      for (final r in rows)
        ExistingContact(
          id: r.read<int>('id'),
          name: r.read<String>('name'),
          kraPin: r.readNullable<String>('kra_pin'),
          values: {for (final c in cols) c: r.data[c]},
        ),
    ];
  }

  /// SHA-256 of [bytes], as hex.
  static String hashOf(List<int> bytes) => sha256.convert(bytes).toString();

  /// The committed, not undone, batch that imported the same file.
  Future<ImportBatchRecord?> sameFile(String hash) =>
      (_db.select(_db.importBatches)
            ..where(
              (b) =>
                  b.fileHash.equals(hash) &
                  b.committedAt.isNotNull() &
                  b.undoneAt.isNull(),
            )
            ..limit(1))
          .getSingleOrNull();

  /// Writes every accepted row of [rows] in one transaction and returns
  /// the batch id. If any write fails, nothing lands.
  Future<int> commit({
    required ImportTarget target,
    required String fileName,
    required String fileHash,
    required String format,
    required Map<ImportField, int> mapping,
    required List<PreviewRow> rows,
    required DateTime at,
  }) => _db.transaction(() async {
    final table = _table(target);
    final cols = _columns[target]!;
    final batch = await _db
        .into(_db.importBatches)
        .insert(
          ImportBatchesCompanion.insert(
            target: target.name,
            fileName: fileName,
            fileHash: fileHash,
            format: format,
            mappingJson: jsonEncode({
              for (final e in mapping.entries) e.key.name: e.value,
            }),
            createdAt: at,
          ),
        );
    final counts = {for (final a in RowAction.values) a: 0};
    for (final row in rows) {
      int? recordId;
      String? before;
      switch (row.action) {
        case RowAction.add:
          final values = {
            for (final c in cols)
              if (row.values[c] != null) c: row.values[c],
          };
          final keys = [...values.keys, 'created_at'];
          recordId = await _db.customInsert(
            'INSERT INTO $table (${keys.join(', ')}) '
            'VALUES (${List.filled(keys.length, '?').join(', ')})',
            variables: [
              for (final v in values.values) Variable(v),
              Variable(at),
            ],
            updates: {_tableInfo(target)},
          );
        case RowAction.merge:
          recordId = row.matchId!;
          final current =
              (await _db
                      .customSelect(
                        'SELECT ${cols.join(', ')} FROM $table WHERE id = ?',
                        variables: [Variable(recordId)],
                      )
                      .getSingle())
                  .data;
          final fill = mergeFill(current, row.values);
          before = jsonEncode({for (final k in fill.keys) k: current[k]});
          if (fill.isNotEmpty) {
            await _db.customUpdate(
              'UPDATE $table SET '
              '${fill.keys.map((k) => '$k = ?').join(', ')} WHERE id = ?',
              variables: [
                for (final v in fill.values) Variable(v),
                Variable(recordId),
              ],
              updates: {_tableInfo(target)},
            );
          }
        case RowAction.skip || RowAction.error:
          break;
      }
      counts[row.action] = counts[row.action]! + 1;
      await _db
          .into(_db.importRows)
          .insert(
            ImportRowsCompanion.insert(
              batchId: batch,
              rowNumber: row.rowNumber,
              action: row.action.name,
              recordId: Value(recordId),
              beforeJson: Value(before),
              error: Value(row.error),
            ),
          );
    }
    await (_db.update(
      _db.importBatches,
    )..where((b) => b.id.equals(batch))).write(
      ImportBatchesCompanion(
        committedAt: Value(at),
        added: Value(counts[RowAction.add]!),
        merged: Value(counts[RowAction.merge]!),
        skipped: Value(counts[RowAction.skip]!),
        failed: Value(counts[RowAction.error]!),
      ),
    );
    return batch;
  });

  /// Committed imports, newest first.
  Future<List<ImportBatchRecord>> batches() =>
      (_db.select(_db.importBatches)
            ..where((b) => b.committedAt.isNotNull())
            ..orderBy([(b) => OrderingTerm.desc(b.id)]))
          .get();

  /// Undoes [batchId] in one transaction: merged fields go back to what
  /// they were, added records are removed, or archived when something
  /// links to them now. Refused when already undone.
  Future<void> undo(int batchId, {required DateTime at}) =>
      _db.transaction(() async {
        final batch = await (_db.select(
          _db.importBatches,
        )..where((b) => b.id.equals(batchId))).getSingle();
        if (batch.undoneAt != null) throw StateError('Already undone');
        final target = ImportTarget.values.byName(batch.target);
        final table = _table(target);
        final rows = await (_db.select(
          _db.importRows,
        )..where((r) => r.batchId.equals(batchId))).get();
        for (final r in rows.reversed) {
          final id = r.recordId;
          if (id == null) continue;
          if (r.action == RowAction.merge.name && r.beforeJson != null) {
            final before = jsonDecode(r.beforeJson!) as Map<String, Object?>;
            if (before.isEmpty) continue;
            await _db.customUpdate(
              'UPDATE $table SET '
              '${before.keys.map((k) => '$k = ?').join(', ')} WHERE id = ?',
              variables: [
                for (final v in before.values) Variable(v),
                Variable(id),
              ],
              updates: {_tableInfo(target)},
            );
          } else if (r.action == RowAction.add.name) {
            if (await _inUse(target, id)) {
              await _db.customUpdate(
                'UPDATE $table SET archived_at = ? WHERE id = ?',
                variables: [Variable(at), Variable(id)],
                updates: {_tableInfo(target)},
              );
            } else {
              await _db.customUpdate(
                'DELETE FROM $table WHERE id = ?',
                variables: [Variable(id)],
                updates: {_tableInfo(target)},
                updateKind: UpdateKind.delete,
              );
            }
          }
        }
        await (_db.update(_db.importBatches)
              ..where((b) => b.id.equals(batchId)))
            .write(ImportBatchesCompanion(undoneAt: Value(at)));
      });

  Future<bool> _inUse(ImportTarget target, int id) async {
    final checks = switch (target) {
      ImportTarget.clients => [
        for (final t in mergedTables) 'SELECT 1 FROM $t WHERE client_id = ?1',
        'SELECT 1 FROM client_merges WHERE kept_client_id = ?1 '
            'OR merged_client_id = ?1',
      ],
      ImportTarget.vendors => [
        'SELECT 1 FROM reimbursable_expenses WHERE vendor_id = ?1',
      ],
    };
    for (final q in checks) {
      final found = await _db
          .customSelect('$q LIMIT 1', variables: [Variable(id)])
          .get();
      if (found.isNotEmpty) return true;
    }
    return false;
  }

  TableInfo<Table, Object?> _tableInfo(ImportTarget t) => switch (t) {
    ImportTarget.clients => _db.clients,
    ImportTarget.vendors => _db.vendors,
  };
}

final contactImportRepositoryProvider = Provider<ContactImportRepository>(
  (ref) => ContactImportRepository(ref.watch(appDatabaseProvider)),
);
