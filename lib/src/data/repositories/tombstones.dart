import 'package:drift/drift.dart';

import '../../domain/ledger/message_identity.dart';
import '../database/app_database.dart';

/// Keeps a tombstone for [row], which the person deleted at [at] (audit
/// A13): the messages behind it and the code it printed, so reading them
/// again, a rescan or a statement line of the same money never adds it
/// back. A row typed by hand has neither, and nothing to keep: its message,
/// when it comes, is still new money.
Future<void> keepTombstone(
  AppDatabase db,
  TransactionRecord row, {
  required DateTime at,
}) async {
  if (row.source == TransactionSource.manual) return;
  if (row.messageHash == null &&
      row.twinMessageHash == null &&
      !printsCode(row.receiptNo)) {
    return;
  }
  await db
      .into(db.tombstones)
      .insertOnConflictUpdate(
        TombstonesCompanion.insert(
          transactionId: Value(row.id),
          accountId: row.accountId,
          messageHash: Value(row.messageHash),
          twinMessageHash: Value(row.twinMessageHash),
          receiptNo: Value(row.receiptNo),
          amountMinor: row.amountMinor,
          direction: row.direction,
          kind: Value(row.kind),
          occurredAt: row.occurredAt,
          deletedAt: at,
        ),
      );
}

/// Lets go of transaction [id]'s tombstone: it is back.
Future<void> forgetTombstone(AppDatabase db, int id) =>
    (db.delete(db.tombstones)..where((t) => t.transactionId.equals(id))).go();

/// Whether [row], about to be stored, is money the person deleted: the
/// same message read again (see [isSameMessage]), or on the same account
/// the same code, amount, way and kind of money (see [sameMoneyKind]), as a
/// statement line of it prints.
Future<bool> isTombstoned(AppDatabase db, TransactionsCompanion row) async {
  String? value(Value<String?> v) => v.present ? v.value : null;
  final hash = value(row.messageHash);
  final receipt = value(row.receiptNo);
  final code = printsCode(receipt);
  // Read from the one evidence record (D1); `tombstones` is still written
  // beside it.
  final t = db.evidence;
  if (hash != null) {
    final found =
        await (db.select(t)..where(
              (t) =>
                  t.kind.equals('tombstone') &
                  (t.messageHash.equals(hash) | t.twinMessageHash.equals(hash)),
            ))
            .get();
    final at = row.occurredAt.value;
    if (found.any(
      (d) => isSameMessage(
        storedAt: d.occurredAt!,
        at: at,
        namesItself: code || printsCode(d.receiptNo),
      ),
    )) {
      return true;
    }
  }
  if (!code || !row.accountId.present) return false;
  final normal = receipt!.trim().toUpperCase();
  final direction = row.direction.value;
  final kind = row.kind.present ? row.kind.value : null;
  final found =
      await (db.select(t)..where(
            (t) =>
                t.kind.equals('tombstone') &
                t.accountId.equals(row.accountId.value) &
                t.amountMinor.equals(row.amountMinor.value) &
                t.receiptNo.trim().upper().equals(normal),
          ))
          .get();
  return found.any(
    (d) => sameMoneyKind(
      TransactionDirection.values.byName(d.direction!),
      d.transactionKind == null
          ? null
          : TransactionKind.values.asNameMap()[d.transactionKind],
      direction,
      kind,
    ),
  );
}
