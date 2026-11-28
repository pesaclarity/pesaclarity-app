import 'package:drift/drift.dart';

import '../database/app_database.dart';

// Money the person says moved to or from another account of theirs pairs
// with that account's own message when it comes. An account added by hand,
// such as cash, gets no messages, so its side is written at once, as it is
// for the savings apps the app keeps (decision 0028): the money leaves one
// account and arrives on the other, an own transfer.

/// The dedupe key of the side written for transaction [id] on an account
/// that gets no messages (see [writeQuietSide]).
String quietSideKey(int id) => 'own-side:$id';

/// Whether no message or statement ever tells about [account]: cash or
/// another account added by hand, that the app does not keep in step itself
/// as it does a savings app, a SACCO, a member of the M-Pesa family or
/// money between spaces.
Future<bool> getsNoMessages(AppDatabase db, Account account) async =>
    const {AccountType.cash, AccountType.other}.contains(account.type) &&
    account.institutionId == null &&
    account.product == null &&
    account.familyOf == null &&
    account.linkedSpaceId == null &&
    !account.type.isBetweenSpaces &&
    await (db.select(db.saccoDetails)
              ..where((s) => s.accountId.equals(account.id))
              ..limit(1))
            .getSingleOrNull() ==
        null;

/// Brings the side of transaction [id] on an account that gets no messages
/// in step with where the person said its money went or came from: written
/// at once and paired with it, moved when they name another account, and
/// removed when they clear it. Returns whether [id] now has such a side.
Future<bool> writeQuietSide(AppDatabase db, int id) async {
  final t = db.transactions;
  final row = await (db.select(
    t,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  if (row == null) return false;
  final key = quietSideKey(id);
  final side =
      await (db.select(t)..where(
            (t) =>
                t.accountId.isNotValue(row.accountId) & t.dedupeKey.equals(key),
          ))
          .getSingleOrNull();
  final targetId = row.transferAccountId;
  final target = targetId == null || targetId == row.accountId
      ? null
      : await (db.select(
          db.accounts,
        )..where((a) => a.id.equals(targetId))).getSingleOrNull();
  final wanted =
      target != null &&
      target.currency == row.currency &&
      await getsNoMessages(db, target);
  if (side != null && (!wanted || side.accountId != target.id)) {
    await (db.update(t)..where((t) => t.transferPairId.equals(side.id))).write(
      const TransactionsCompanion(transferPairId: Value(null)),
    );
    await (db.delete(t)..where((t) => t.id.equals(side.id))).go();
  } else if (side != null) {
    // The payment read again: its side follows.
    await (db.update(t)..where((t) => t.id.equals(side.id))).write(
      TransactionsCompanion(
        occurredAt: Value(row.occurredAt),
        amountMinor: Value(row.amountMinor),
      ),
    );
    return true;
  }
  if (!wanted) return false;
  final pairedElsewhere =
      row.transferPairId != null && row.transferPairId != side?.id;
  if (pairedElsewhere) return false;
  final mirror = await db
      .into(t)
      .insert(
        TransactionsCompanion.insert(
          accountId: target.id,
          occurredAt: row.occurredAt,
          amountMinor: row.amountMinor,
          currency: Value(row.currency),
          direction: row.direction == TransactionDirection.outflow
              ? TransactionDirection.inflow
              : TransactionDirection.outflow,
          source: TransactionSource.manual,
          dedupeKey: Value(key),
          transferPairId: Value(id),
          transferAccountId: Value(row.accountId),
        ),
      );
  await (db.update(t)..where((t) => t.id.equals(id))).write(
    TransactionsCompanion(transferPairId: Value(mirror)),
  );
  return true;
}

/// Removes the side [writeQuietSide] wrote for [id], or the one [id] is,
/// when the person unmatches the two.
Future<void> removeQuietSides(AppDatabase db, Iterable<int> ids) async {
  final keys = [for (final id in ids) quietSideKey(id)];
  if (keys.isEmpty) return;
  await (db.delete(db.transactions)..where(
        (t) =>
            t.dedupeKey.isIn(keys) &
            t.source.equalsValue(TransactionSource.manual),
      ))
      .go();
}

/// Runs [writeQuietSide] over every transaction stored as moved to or from
/// an account that gets no messages and still waiting for its other side,
/// as an earlier version left them. Returns how many got their side.
Future<int> writeStoredQuietSides(AppDatabase db) async {
  final rows =
      await (db.select(db.transactions)..where(
            (t) => t.transferAccountId.isNotNull() & t.transferPairId.isNull(),
          ))
          .get();
  var written = 0;
  for (final row in rows) {
    if (await writeQuietSide(db, row.id)) written++;
  }
  return written;
}
