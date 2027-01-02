import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import '../../domain/ledger/message_identity.dart';
import '../../domain/time/calendar.dart';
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
          amountMinor: Value(row.amountMinor),
          direction: Value(row.direction),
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
      (d) => d.amountMinor == null
          // Purged (D-12): only its day is kept.
          ? CalendarDate.local(d.occurredAt!) == CalendarDate.local(at)
          : isSameMessage(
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
  // Purged (D-12): the code, hashed, on the account is enough.
  final purged =
      await (db.select(t)..where(
            (t) =>
                t.kind.equals('tombstone') &
                t.accountId.equals(row.accountId.value) &
                t.receiptNo.equals(hashedCode(normal)),
          ))
          .get();
  if (purged.isNotEmpty) return true;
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

/// How a purged tombstone keeps the code a message printed (D-12): `h:`
/// and the SHA-256 of [normal], the code trimmed and upper-cased.
String hashedCode(String normal) => 'h:${sha256.convert(utf8.encode(normal))}';

/// Cuts transaction [id]'s tombstone down to what stops reimport (Phase 1,
/// D-12): its message hashes, its account, its day, and its code hashed.
/// The amount, way, kind and time go. Safe to run again.
Future<void> purgeTombstone(
  AppDatabase db,
  int id, {
  required DateTime at,
}) async {
  final row = await (db.select(
    db.tombstones,
  )..where((t) => t.transactionId.equals(id))).getSingleOrNull();
  if (row == null || row.purgedAt != null) return;
  final code = row.receiptNo;
  await (db.update(
    db.tombstones,
  )..where((t) => t.transactionId.equals(id))).write(
    TombstonesCompanion(
      receiptNo: Value(
        printsCode(code) ? hashedCode(code!.trim().toUpperCase()) : null,
      ),
      amountMinor: const Value(null),
      direction: const Value(null),
      kind: const Value(null),
      occurredAt: Value(CalendarDate.local(row.occurredAt).startInstant),
      purgedAt: Value(at),
    ),
  );
}
