import 'package:drift/drift.dart';

import '../database/app_database.dart';

/// [ReconciliationItems.subjectKind] of money borrowed in a transaction
/// that no debt holds (version 108, NW-1).
const borrowingSubject = 'borrowing';

/// [ReconciliationItems.reason] of a "Not borrowed" answer.
const notBorrowedReason = 'not_borrowed';

// "Is this one of your debts?" (Phase 1, NW-1). Money borrowed that no
// debt holds counts beside the debts until the person answers; each answer
// is kept and can be taken back:
// - "It's [a debt]" links the transaction to that debt ([linkBorrowing]);
//   the debt's opening already leaves out what its linked money borrowed,
//   so it is counted once.
// - "A new debt" adds a debt for it, linked ([newDebtFromBorrowing]).
// - "Not borrowed" keeps the answer as a dismissed item
//   ([markNotBorrowed]); the transaction itself is not changed.

/// The transactions answered "Not borrowed".
Future<Set<int>> notBorrowedIds(AppDatabase db) async {
  final r = db.reconciliationItems;
  return {
    for (final row
        in await (db.select(r)..where(
              (t) =>
                  t.subjectKind.equals(borrowingSubject) &
                  t.status.equals('dismissed'),
            ))
            .get())
      row.subjectId,
  };
}

/// "Not borrowed": [transactionId]'s money was not borrowed. Kept as a
/// dismissed item of its amount; answering again changes nothing.
Future<void> markNotBorrowed(AppDatabase db, int transactionId, DateTime at) =>
    db.transaction(() async {
      final t = await _transaction(db, transactionId);
      final r = db.reconciliationItems;
      final kept = await _item(db, transactionId);
      if (kept != null) {
        await (db.update(r)..where((i) => i.id.equals(kept.id))).write(
          ReconciliationItemsCompanion(
            status: const Value('dismissed'),
            reason: const Value(notBorrowedReason),
            resolvedAt: Value(kept.resolvedAt ?? at),
          ),
        );
        return;
      }
      final account = await (db.select(
        db.accounts,
      )..where((a) => a.id.equals(t.accountId))).getSingle();
      await db
          .into(r)
          .insert(
            ReconciliationItemsCompanion.insert(
              subjectKind: borrowingSubject,
              subjectId: transactionId,
              toAt: t.occurredAt,
              amountMinor: t.amountMinor,
              currency: account.currency,
              status: const Value('dismissed'),
              reason: const Value(notBorrowedReason),
              createdAt: at,
              resolvedAt: Value(at),
            ),
          );
    });

/// Takes back "Not borrowed" for [transactionId]: it is asked about again.
/// The answer stays on file, reopened.
Future<void> askAgain(AppDatabase db, int transactionId) async {
  final r = db.reconciliationItems;
  await (db.update(r)..where(
        (i) =>
            i.subjectKind.equals(borrowingSubject) &
            i.subjectId.equals(transactionId) &
            i.status.equals('dismissed'),
      ))
      .write(
        const ReconciliationItemsCompanion(
          status: Value('open'),
          resolvedAt: Value(null),
        ),
      );
}

/// "It's [debtId]": [transactionId]'s money is that debt's. Throws
/// [ArgumentError] for a transaction that is not money in, or a debt in
/// another currency.
Future<void> linkBorrowing(AppDatabase db, int transactionId, int debtId) =>
    db.transaction(() async {
      final t = await _transaction(db, transactionId);
      if (t.direction != TransactionDirection.inflow) {
        throw ArgumentError.value(
          transactionId,
          'transactionId',
          'not money in',
        );
      }
      final debt = await (db.select(
        db.debts,
      )..where((d) => d.id.equals(debtId))).getSingle();
      final account = await (db.select(
        db.accounts,
      )..where((a) => a.id.equals(t.accountId))).getSingle();
      if (debt.currency != account.currency) {
        throw ArgumentError.value(debtId, 'debtId', 'another currency');
      }
      await (db.update(db.transactions)
            ..where((x) => x.id.equals(transactionId)))
          .write(TransactionsCompanion(debtId: Value(debtId)));
    });

/// "A new debt": adds a debt owed to [lender] of [type] for
/// [transactionId]'s money, linked to it, and returns its id. What it
/// started at is the money that came in; the debt's balance then follows
/// its records.
Future<int> newDebtFromBorrowing(
  AppDatabase db,
  int transactionId, {
  required String lender,
  required DebtType type,
}) => db.transaction(() async {
  final t = await _transaction(db, transactionId);
  if (t.direction != TransactionDirection.inflow) {
    throw ArgumentError.value(transactionId, 'transactionId', 'not money in');
  }
  final account = await (db.select(
    db.accounts,
  )..where((a) => a.id.equals(t.accountId))).getSingle();
  final id = await db
      .into(db.debts)
      .insert(
        DebtsCompanion.insert(
          lender: lender,
          type: type,
          currency: Value(account.currency),
          startingBalanceMinor: t.amountMinor,
          isFormal: Value(type != DebtType.family),
        ),
      );
  await (db.update(db.transactions)..where((x) => x.id.equals(transactionId)))
      .write(TransactionsCompanion(debtId: Value(id)));
  return id;
});

Future<TransactionRecord> _transaction(AppDatabase db, int id) =>
    (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();

Future<ReconciliationItemRow?> _item(AppDatabase db, int transactionId) =>
    (db.select(db.reconciliationItems)..where(
          (i) =>
              i.subjectKind.equals(borrowingSubject) &
              i.subjectId.equals(transactionId),
        ))
        .getSingleOrNull();
