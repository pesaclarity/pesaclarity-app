import 'package:drift/drift.dart';

import '../../domain/ledger/account_item.dart';
import '../database/app_database.dart';

/// [ReconciliationItems.subjectKind] of an account.
const accountSubject = 'account';

/// [ReconciliationItems.subjectKind] of the Fuliza owed on an M-Pesa
/// account (version 104, FZ-1).
const fulizaSubject = 'fuliza';

/// The open items of [db]'s accounts (SS-1) and of their Fuliza owed
/// (FZ-1), oldest first, each with what the person said when it is kept.
Future<List<AccountItem>> openAccountItems(AppDatabase db) async {
  final r = db.reconciliationItems;
  final o = db.balanceObservations;
  final a = db.accounts;
  final rows =
      await (db.select(r).join([
              innerJoin(a, a.id.equalsExp(r.subjectId)),
              leftOuterJoin(o, o.id.equalsExp(r.toObservationId)),
            ])
            ..where(
              r.subjectKind.isIn([accountSubject, fulizaSubject]) &
                  r.status.equals('open'),
            )
            ..orderBy([OrderingTerm.asc(r.toAt), OrderingTerm.asc(r.id)]))
          .get();
  return [
    for (final row in rows)
      AccountItem(
        id: row.readTable(r).id,
        accountId: row.readTable(a).id,
        accountName: row.readTable(a).name,
        at: row.readTable(r).toAt,
        amountMinor: row.readTable(r).amountMinor,
        currency: row.readTable(r).currency,
        typedMinor:
            row.readTable(r).statedMinor ??
            row.readTableOrNull(o)?.balanceMinor,
        fuliza: row.readTable(r).subjectKind == fulizaSubject,
      ),
  ];
}

/// "I owe a different amount" (FZ-1): the person says [saidMinor] is owed
/// on [accountId]'s Fuliza where the records count [owedMinor]. Kept as an
/// open item of the difference, with what they said; nothing is posted and
/// owed keeps counting what the records show, as no message backs the
/// person's figure. Returns the item's id, or null when the two agree.
/// While one is open for the account, that one's id is returned and
/// nothing is added.
Future<int?> addFulizaItem(
  AppDatabase db, {
  required int accountId,
  required int owedMinor,
  required int saidMinor,
  required DateTime at,
}) => db.transaction(() async {
  if (saidMinor == owedMinor) return null;
  final open = await openFulizaItemId(db, accountId);
  if (open != null) return open;
  final account = await (db.select(
    db.accounts,
  )..where((a) => a.id.equals(accountId))).getSingle();
  return db
      .into(db.reconciliationItems)
      .insert(
        ReconciliationItemsCompanion.insert(
          subjectKind: fulizaSubject,
          subjectId: accountId,
          toAt: at,
          amountMinor: saidMinor - owedMinor,
          currency: account.currency,
          statedMinor: Value(saidMinor),
          createdAt: at,
        ),
      );
});

/// The open Fuliza item of [accountId], or null.
Future<int?> openFulizaItemId(AppDatabase db, int accountId) async {
  final r = db.reconciliationItems;
  final row =
      await (db.select(r)
            ..where(
              (t) =>
                  t.subjectKind.equals(fulizaSubject) &
                  t.subjectId.equals(accountId) &
                  t.status.equals('open'),
            )
            ..limit(1))
          .getSingleOrNull();
  return row?.id;
}

/// "The statement is right": [itemId] is resolved by the person as a
/// correction of what they typed. Nothing is posted, as the books already
/// follow the statement; the typed figure stays in the history. An item
/// already closed is left as it is.
Future<void> acceptStatement(AppDatabase db, int itemId, DateTime at) async {
  final r = db.reconciliationItems;
  await (db.update(
    r,
  )..where((t) => t.id.equals(itemId) & t.status.equals('open'))).write(
    ReconciliationItemsCompanion(
      status: const Value('resolved'),
      resolution: const Value('correction'),
      resolvedBy: const Value('person'),
      resolvedAt: Value(at),
    ),
  );
}
