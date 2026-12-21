import 'package:drift/drift.dart';

import '../database/app_database.dart';

/// What [CorrectionTrail] calls each act.
abstract final class TrailAction {
  static const setBalance = 'set_balance';
  static const gapCorrection = 'gap_correction';
  static const fulizaPaid = 'fuliza_paid';
  static const undone = 'undone';
  static const restored = 'restored';
  static const repairRemoved = 'repair_removed';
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
