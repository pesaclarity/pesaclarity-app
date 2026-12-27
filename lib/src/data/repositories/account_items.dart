import 'package:drift/drift.dart';

import '../../domain/ledger/account_item.dart';
import '../database/app_database.dart';

/// [ReconciliationItems.subjectKind] of an account.
const accountSubject = 'account';

/// The open items of [db]'s accounts (SS-1), oldest first, each with what
/// the person typed when an observation is kept.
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
              r.subjectKind.equals(accountSubject) & r.status.equals('open'),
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
        typedMinor: row.readTableOrNull(o)?.balanceMinor,
      ),
  ];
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
