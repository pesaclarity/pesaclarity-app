import 'dart:convert';

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import 'transaction_edits.dart' show DeletedTransaction;

/// What [CorrectionTrail] calls each act.
abstract final class TrailAction {
  static const setBalance = 'set_balance';
  static const gapCorrection = 'gap_correction';
  static const fulizaPaid = 'fuliza_paid';
  static const undone = 'undone';
  static const restored = 'restored';
  static const repairRemoved = 'repair_removed';
  static const copyRemoved = 'copy_removed';
}

/// Keeps one act on transaction [row] in the correction trail (audits B7,
/// B9, B11). Call it inside the database transaction that does the act.
Future<void> keepInTrail(
  AppDatabase db, {
  required TransactionRecord row,
  required String action,
  required DateTime at,
  String? reason,
  int? checkpointId,
  int? keptId,
  int? repairVersion,
  String? snapshot,
}) => db
    .into(db.correctionTrail)
    .insert(
      CorrectionTrailCompanion.insert(
        transactionId: row.id,
        accountId: row.accountId,
        action: action,
        at: at,
        occurredAt: row.occurredAt,
        reason: Value(reason),
        checkpointId: Value(checkpointId),
        keptId: Value(keptId),
        repairVersion: Value(repairVersion),
        snapshot: Value(snapshot),
      ),
    );

/// The trail of transaction [id], oldest first.
Future<List<CorrectionTrailRow>> trailOf(AppDatabase db, int id) =>
    (db.select(db.correctionTrail)
          ..where((t) => t.transactionId.equals(id))
          ..orderBy([(t) => OrderingTerm.asc(t.id)]))
        .get();

/// Keeps [copy], about to be removed as the same money as [kept], in
/// Recently deleted with [why] and in the correction trail as [action]
/// (audits B11, B10): never a silent removal. Call it inside the database
/// transaction that removes it, before the row goes.
Future<void> keepRemoved(
  AppDatabase db, {
  required TransactionRecord copy,
  required TransactionRecord kept,
  required String why,
  required String action,
  required DateTime at,
  int? repairVersion,
}) async {
  final tags = [
    for (final t in await (db.select(
      db.transactionTags,
    )..where((t) => t.transactionId.equals(copy.id))).get())
      t.tagId,
  ];
  final snapshot = jsonEncode(
    DeletedTransaction(row: copy, tagIds: tags, reason: why).toJson(),
  );
  await db
      .into(db.deletedTransactions)
      .insertOnConflictUpdate(
        DeletedTransactionsCompanion.insert(
          transactionId: Value(copy.id),
          occurredAt: copy.occurredAt,
          deletedAt: at,
          snapshot: snapshot,
          // Phase 1, S4: the balance check removed it.
          deletedBy: const Value('balance_check'),
          source: const Value('balance_check'),
          restoredAt: const Value(null),
        ),
      );
  await keepInTrail(
    db,
    row: copy,
    action: action,
    at: at,
    reason: why,
    keptId: kept.id,
    repairVersion: repairVersion,
    snapshot: snapshot,
  );
}
