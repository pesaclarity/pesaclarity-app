import 'package:drift/drift.dart';

import '../../../data/database/app_database.dart';
import '../../../data/repositories/accounts_repository.dart' show isPochiColumn;
import '../../../data/repositories/message_reads_repository.dart';
import '../../../data/repositories/savings_links.dart';
import '../../../data/repositories/space_move_repository.dart'
    show heldFromMove;
import '../../../data/repositories/transaction_edits.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/accounts/mpesa_lines.dart';
import '../../../domain/spaces/account_ownership.dart'
    show routeByAccount, routeByUser;

/// Payments in [db] since [since] on accounts of the [institutions], on the
/// M-Pesa [lines] and, with [withPochi], on the owner's Pochi, that are not
/// own transfers. Newest first.
Future<List<(TransactionRecord, Account)>> recentOnSharedLines(
  AppDatabase db, {
  required Iterable<String> institutions,
  required List<String> lines,
  required bool withPochi,
  required DateTime since,
}) async {
  final t = db.transactions;
  final a = db.accounts;
  final shared =
      a.institutionId.isIn(institutions) |
      (a.institutionId.equals(mpesaInstitutionId) & a.reference.isIn(lines)) |
      (a.institutionId.equals(mpesaInstitutionId) &
          isPochiColumn(a.reference) &
          Constant(withPochi));
  final rows =
      await (db.select(t).join([innerJoin(a, a.id.equalsExp(t.accountId))])
            ..where(
              shared &
                  t.occurredAt.isBiggerOrEqualValue(since) &
                  t.transferPairId.isNull() &
                  // Kept here by an answer or a rule: decided.
                  t.routeSource.isNull(),
            )
            ..orderBy([
              OrderingTerm.desc(t.occurredAt),
              // Same moment: the later row first, so the order never
              // depends on the query plan.
              OrderingTerm.desc(t.id),
            ]))
          .get();
  return [for (final row in rows) (row.readTable(t), row.readTable(a))];
}

/// Says on transaction [id] why it stays where it is (`route_source`):
/// [why] is [routeByUser] for the person's answer, which nothing changes
/// after, or a rule's. An answer the person gave is never overwritten by a
/// rule.
Future<void> keepWhere(AppDatabase db, int id, {required String why}) async {
  final t = db.transactions;
  await (db.update(t)..where(
        (r) =>
            r.id.equals(id) &
            (Constant(why == routeByUser) |
                r.routeSource.isNull() |
                r.routeSource.equals(routeByUser).not()),
      ))
      .write(TransactionsCompanion(routeSource: Value(why)));
}

/// The transactions on [accountIds] in [db] that may follow their
/// account's owner to another space (D-28): every one, however old, but a
/// transfer between two accounts here and one the person placed
/// (`route_source = user`).
Future<List<int>> movableOnAccounts(
  AppDatabase db,
  Iterable<int> accountIds,
) async {
  final ids = accountIds.toList();
  if (ids.isEmpty) return const [];
  final t = db.transactions;
  final rows =
      await (db.selectOnly(t)
            ..addColumns([t.id])
            ..where(
              t.accountId.isIn(ids) &
                  t.transferPairId.isNull() &
                  (t.routeSource.isNull() |
                      t.routeSource.equals(routeByUser).not()),
            )
            ..orderBy([OrderingTerm.asc(t.occurredAt), OrderingTerm.asc(t.id)]))
          .get();
  return [for (final r in rows) r.read(t.id)!];
}

/// What moving [ids] in [db] takes: how many, money in and out, as
/// [MoneyTotals].
Future<MoneyTotals> totalsOf(AppDatabase db, List<int> ids) async {
  if (ids.isEmpty) return MoneyTotals.none;
  final t = db.transactions;
  var inMinor = 0;
  var outMinor = 0;
  for (var i = 0; i < ids.length; i += 500) {
    final chunk = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
    final rows = await (db.select(t)..where((r) => r.id.isIn(chunk))).get();
    for (final r in rows) {
      if (r.direction == TransactionDirection.inflow) {
        inMinor += r.amountMinor;
      } else {
        outMinor += r.amountMinor + r.feeMinor;
      }
    }
  }
  return MoneyTotals(count: ids.length, inMinor: inMinor, outMinor: outMinor);
}

/// How many payments, and money in, on [accountId] in [db].
Future<MoneyTotals> inflowsOn(AppDatabase db, int accountId) async {
  final t = db.transactions;
  final rows =
      await (db.select(t)..where(
            (r) =>
                r.accountId.equals(accountId) &
                r.direction.equalsValue(TransactionDirection.inflow) &
                r.transferPairId.isNull(),
          ))
          .get();
  return MoneyTotals(
    count: rows.length,
    inMinor: rows.fold(0, (sum, r) => sum + r.amountMinor),
    outMinor: 0,
  );
}

/// The payments on [accountId] in [db] the person placed themselves
/// (`route_source = user`), which no owner change moves.
Future<int> placedOn(AppDatabase db, int accountId) async {
  final t = db.transactions;
  final count = t.id.count();
  final row =
      await (db.selectOnly(t)
            ..addColumns([count])
            ..where(
              t.accountId.equals(accountId) & t.routeSource.equals(routeByUser),
            ))
          .getSingle();
  return row.read(count) ?? 0;
}

/// The last balance a message printed on [accountId] in [db], if any.
Future<int?> lastBalanceOn(AppDatabase db, int accountId) async {
  final t = db.transactions;
  final row =
      await (db.select(t)
            ..where(
              (r) =>
                  r.accountId.equals(accountId) &
                  r.balanceAfterMinor.isNotNull(),
            )
            ..orderBy([
              (r) => OrderingTerm.desc(r.occurredAt),
              (r) => OrderingTerm.desc(r.id),
            ])
            ..limit(1))
          .getSingleOrNull();
  return row?.balanceAfterMinor;
}

/// The payments in [db], a space money was moved into, that came from
/// [fromSpaceId]'s account [accountId] because of who owns it
/// (`route_source = account`): those that go back when its owner changes.
Future<List<int>> routedByOwnerFrom(
  AppDatabase db, {
  required String fromSpaceId,
  required int accountId,
}) async {
  final t = db.transactions;
  final a = db.accounts;
  final rows =
      await (db.selectOnly(t).join([innerJoin(a, a.id.equalsExp(t.accountId))])
            ..addColumns([t.id])
            ..where(
              a.type.equalsValue(AccountType.ownersAccount) &
                  a.linkedSpaceId.equals(fromSpaceId) &
                  a.linkedAccountId.equals(accountId) &
                  t.routeSource.equals(routeByAccount),
            ))
          .get();
  return [for (final r in rows) r.read(t.id)!];
}

/// Payments out of [db] since [since] that nothing has sorted yet: no link,
/// transfer, category or payee, and not on a space's own accounts. Newest
/// first.
Future<List<(TransactionRecord, Account)>> recentUnsortedOutflows(
  AppDatabase db, {
  required DateTime since,
}) async {
  final t = db.transactions;
  final a = db.accounts;
  final rows =
      await (db.select(t).join([innerJoin(a, a.id.equalsExp(t.accountId))])
            ..where(
              t.occurredAt.isBiggerOrEqualValue(since) &
                  t.direction.equalsValue(TransactionDirection.outflow) &
                  t.linkId.isNull() &
                  t.transferPairId.isNull() &
                  t.transferAccountId.isNull() &
                  t.categoryOverrideId.isNull() &
                  t.autoCategoryId.isNull() &
                  t.payeeId.isNull() &
                  a.type.isNotInValues([
                    AccountType.heldForSpace,
                    AccountType.ownersAccount,
                    AccountType.paidBySpace,
                  ]),
            )
            ..orderBy([
              OrderingTerm.desc(t.occurredAt),
              // Same moment: the later row first, so the order never
              // depends on the query plan.
              OrderingTerm.desc(t.id),
            ]))
          .get();
  return [for (final row in rows) (row.readTable(t), row.readTable(a))];
}

/// Turns the foreign key checks of [db] on or off.
Future<void> setForeignKeys(AppDatabase db, {required bool on}) =>
    db.customStatement('PRAGMA foreign_keys = ${on ? 'ON' : 'OFF'}');

/// Why a transaction cleared with a date range is in Recently deleted.
const clearedReason = 'Cleared with a date range';

/// Removes what happened from [from] up to [to] in [db]. Its
/// transactions go to Recently deleted for 30 days, each with its full
/// snapshot (owner, 29 Dec 2026); what Recently deleted already holds
/// stays there. Rows that point at what goes let go of it, as the
/// database's own rules say.
Future<void> clearSpaceRange(
  AppDatabase db,
  DateTime from,
  DateTime to, {
  required DateTime at,
}) => db.transaction(() async {
  final ids = [
    for (final t
        in await (db.select(db.transactions)..where(
              (t) =>
                  t.occurredAt.isBiggerOrEqualValue(from) &
                  t.occurredAt.isSmallerThanValue(to),
            ))
            .get())
      t.id,
  ];
  if (ids.isNotEmpty) {
    await setAsideMessagesOf(db, ids);
    await TransactionEdits(
      db,
      DriftTransactionsRepository(db),
      clock: () => at,
    ).clearAll(ids, reason: clearedReason);
  }
  await (db.delete(db.sales)..where(
        (s) =>
            s.soldAt.isBiggerOrEqualValue(from) &
            s.soldAt.isSmallerThanValue(to),
      ))
      .go();
  await (db.delete(db.quickRecords)..where(
        (q) => q.at.isBiggerOrEqualValue(from) & q.at.isSmallerThanValue(to),
      ))
      .go();
  await clearSavingsRange(db, from, to);
});

/// How many payments, and their money in and out (fees included), in
/// minor units.
class MoneyTotals {
  const MoneyTotals({
    required this.count,
    required this.inMinor,
    required this.outMinor,
  });

  factory MoneyTotals.of(({int count, int inMinor, int outMinor}) t) =>
      MoneyTotals(count: t.count, inMinor: t.inMinor, outMinor: t.outMinor);

  static const none = MoneyTotals(count: 0, inMinor: 0, outMinor: 0);

  final int count;
  final int inMinor;
  final int outMinor;

  MoneyTotals operator +(MoneyTotals other) => MoneyTotals(
    count: count + other.count,
    inMinor: inMinor + other.inMinor,
    outMinor: outMinor + other.outMinor,
  );
}

/// [ids] in [db] but those whose message key (dedupe key, else message
/// hash) is one of [keys].
Future<List<int>> withoutKeys(
  AppDatabase db,
  List<int> ids,
  Set<String> keys,
) async {
  if (keys.isEmpty || ids.isEmpty) return ids;
  final out = <int>[];
  for (var i = 0; i < ids.length; i += 500) {
    final chunk = ids.sublist(i, (i + 500).clamp(0, ids.length));
    for (final r in await (db.select(
      db.transactions,
    )..where((t) => t.id.isIn(chunk))).get()) {
      if (!keys.contains(r.dedupeKey ?? r.messageHash)) out.add(r.id);
    }
  }
  return out;
}

/// What a move of some payments does to them, worked out before it is
/// made (the Move preview): those held where they are, and how the rest
/// arrive in the space they go to.
class MoveBreakdown {
  const MoveBreakdown({
    this.moving = const [],
    this.held = const [],
    this.needsCategory = const [],
    this.noCategoryIn = 0,
  });

  static const none = MoveBreakdown();

  /// The payments that move.
  final List<int> moving;

  /// Why each payment that stays is held: a live invoice payment, a
  /// client's receipt or credit, a reimbursable expense or a savings
  /// account the app keeps. A move never takes these (HX-7).
  final List<String> held;

  /// The names of the categories of moving payments that are not in the
  /// space they go to, one for each payment. They arrive with none.
  final List<String> needsCategory;

  /// Money in that arrives with no category, to wait for review there
  /// (HX-6), whether it had none or its category is not there.
  final int noCategoryIn;

  MoveBreakdown operator +(MoveBreakdown other) => MoveBreakdown(
    moving: [...moving, ...other.moving],
    held: [...held, ...other.held],
    needsCategory: [...needsCategory, ...other.needsCategory],
    noCategoryIn: noCategoryIn + other.noCategoryIn,
  );
}

/// [ids] in [db] as a move to a space whose category keys are [keysThere]
/// would take them: held ones by the same checks the move makes, and how
/// the rest arrive. A category arrives when one with its key is there.
Future<MoveBreakdown> breakdownOf(
  AppDatabase db,
  List<int> ids,
  Set<String> keysThere,
) async {
  if (ids.isEmpty) return MoveBreakdown.none;
  final categories = {
    for (final c in await db.select(db.categories).get()) c.id: c,
  };
  final moving = <int>[];
  final held = <String>[];
  final needs = <String>[];
  var noCategoryIn = 0;
  for (var i = 0; i < ids.length; i += 500) {
    final chunk = ids.sublist(i, (i + 500).clamp(0, ids.length));
    for (final r in await (db.select(
      db.transactions,
    )..where((t) => t.id.isIn(chunk))).get()) {
      final why =
          await heldFromMove(db, r.id) ??
          (await isSavingsLinked(db, r.id) ? 'a savings account' : null);
      if (why != null) {
        held.add(why);
        continue;
      }
      moving.add(r.id);
      final category = categories[r.categoryOverrideId ?? r.autoCategoryId];
      final arrives = keysThere.contains(category?.key);
      if (arrives) continue;
      if (r.direction == TransactionDirection.inflow) {
        noCategoryIn++;
      } else if (category != null) {
        needs.add(category.name);
      }
    }
  }
  return MoveBreakdown(
    moving: moving,
    held: held,
    needsCategory: needs,
    noCategoryIn: noCategoryIn,
  );
}

/// The category keys in [db].
Future<Set<String>> categoryKeys(AppDatabase db) async => {
  for (final c in await (db.select(
    db.categories,
  )..where((c) => c.key.isNotNull())).get())
    c.key!,
};
