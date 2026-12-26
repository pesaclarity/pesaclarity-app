import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/time/clock.dart';
import '../../domain/ledger/fuliza_debt.dart' show fulizaPaidNote;
import '../database/app_database.dart';
import '../database/database_providers.dart';
import '../database/integrity_triggers.dart';
import 'correction_trail.dart';
import 'message_reads_repository.dart';
import 'savings_links.dart';
import 'transaction_edits.dart';
import 'transactions_repository.dart';

export '../../domain/ledger/fuliza_debt.dart' show fulizaPaidNote;

/// Corrections and fixes that keep each account's balance true. Payments
/// themselves are never edited: a correction is its own visible entry, a
/// copy is removed whole, a payment is moved whole.
abstract interface class BalancesRepository {
  /// Records that [accountId] really holds [statedMinor] at [at]: a
  /// "Balance correction" for [differenceMinor] (what it holds less what
  /// the app showed), which becomes the account's new checkpoint. For
  /// M-Pesa, [statedMinor] is the wallet less any Fuliza owed, so it may be
  /// below zero. Returns the correction's id. With [checkpointId], it
  /// answers the gap in that transaction's reported balance; the
  /// correction trail keeps both.
  Future<int> setBalance(
    int accountId, {
    required int statedMinor,
    required int differenceMinor,
    required DateTime at,
    required String currency,
    int? checkpointId,
  });

  /// Records a correction of [differenceMinor] at [at] on [accountId] that
  /// explains a gap between two reported balances. It is not a checkpoint.
  /// [checkpointId] is the transaction whose reported balance has the gap;
  /// the correction trail keeps it.
  Future<int> addGapCorrection(
    int accountId, {
    required int differenceMinor,
    required DateTime at,
    required String currency,
    int? checkpointId,
  });

  /// Records that the Fuliza on M-Pesa account [accountId] is paid, as the
  /// person says: a visible "Fuliza is paid" correction at [at] that keeps
  /// the wallet at [walletMinor] and owes nothing, so the account is worth
  /// [owedMinor] more. Undone like any correction. Returns its id.
  Future<int> markFulizaPaid(
    int accountId, {
    required int walletMinor,
    required int owedMinor,
    required DateTime at,
    required String currency,
  });

  /// Records that M-Pesa kept [amountMinor] of money in on [accountId] to
  /// repay Fuliza, at [at], as the person says: a Fuliza repayment added by
  /// hand. Returns its id.
  Future<int> addFulizaRepayment(
    int accountId, {
    required int amountMinor,
    required DateTime at,
    required String currency,
  });

  /// Removes correction [id]. Only corrections can be undone this way. A
  /// correction that a balance typed for a savings account showed is undone
  /// by removing that balance, which takes any interest it showed with it.
  /// Never silent (audit B7): the correction goes to Recently deleted, and
  /// the correction trail keeps what it was for good.
  Future<void> undoCorrection(int id);

  /// Removes [copyId], a duplicate of [keptId]: links to the copy (sales,
  /// quick records, tags) move to the one kept. The copy goes to Recently
  /// deleted and the correction trail keeps it. A copy's entry on a savings
  /// account the app keeps goes with it. Returns what moved, for
  /// [putBackCopy]; null when either row is gone.
  Future<RemovedCopy?> removeCopy(int copyId, {required int keptId});

  /// Undoes [removeCopy]: the copy comes back from Recently deleted with
  /// its tags and links, what moved to the row kept moves back, and the
  /// correction trail keeps the restore. Returns false when it cannot come
  /// back.
  Future<bool> putBackCopy(RemovedCopy removed);

  /// Moves transaction [id] to [accountId], whole. An entry on a savings
  /// account the app keeps stays there; a payment that has such an entry
  /// takes it along. Returns the account it was on, for moving it back;
  /// null when it did not move.
  Future<int?> moveToAccount(int id, int accountId);

  /// Adds an account without messages, such as cash, holding [balanceMinor]
  /// from [at]. Returns its id.
  Future<int> addAccount({
    required String name,
    required AccountType type,
    required String currency,
    required int balanceMinor,
    required DateTime at,
  });
}

/// What "Remove the copy" moved from copy [copyId] to row [keptId], so
/// that [BalancesRepository.putBackCopy] puts back exactly that.
class RemovedCopy {
  const RemovedCopy({
    required this.copyId,
    required this.keptId,
    this.salePaymentIds = const [],
    this.quickRecordIds = const [],
    this.tagIdsAdded = const [],
    this.messagesSetAside = const [],
  });

  final int copyId;
  final int keptId;

  /// Sale payments and quick records that pointed at the copy.
  final List<int> salePaymentIds;
  final List<int> quickRecordIds;

  /// The copy's tags the row kept did not have.
  final List<int> tagIdsAdded;

  /// The copy's messages set aside by the removal, not before it.
  final List<String> messagesSetAside;
}

/// Why the balance check's "Remove the copy" took a row out, as Recently
/// deleted shows it.
const removedCopyWhy = 'Removed as a copy in the balance check';

/// The name on a Fuliza repayment added from a gap.
const fulizaRepaymentName = 'Fuliza M-Pesa';

class DriftBalancesRepository implements BalancesRepository {
  DriftBalancesRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  /// Adds correction [row] and keeps the act in the correction trail.
  Future<int> _add(
    TransactionsCompanion row,
    String action, {
    int? checkpointId,
  }) => _db.transaction(() async {
    final id = await _db.into(_db.transactions).insert(row);
    final added = await (_db.select(
      _db.transactions,
    )..where((t) => t.id.equals(id))).getSingle();
    await keepInTrail(
      _db,
      row: added,
      action: action,
      at: _clock(),
      checkpointId: checkpointId,
    );
    return id;
  });

  TransactionsCompanion _correction(
    int accountId, {
    required int differenceMinor,
    required DateTime at,
    required String currency,
    int? statedMinor,
    String? note,
  }) => TransactionsCompanion.insert(
    accountId: accountId,
    occurredAt: at,
    amountMinor: differenceMinor.abs(),
    direction: differenceMinor < 0
        ? TransactionDirection.outflow
        : TransactionDirection.inflow,
    kind: const Value(TransactionKind.correction),
    currency: Value(currency),
    source: TransactionSource.manual,
    balanceAfterMinor: Value(statedMinor),
    item: Value(note),
  );

  @override
  Future<int> addFulizaRepayment(
    int accountId, {
    required int amountMinor,
    required DateTime at,
    required String currency,
  }) => _db
      .into(_db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: accountId,
          occurredAt: at,
          amountMinor: amountMinor,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.fulizaRepayment),
          currency: Value(currency),
          source: TransactionSource.manual,
          counterpartyName: const Value(fulizaRepaymentName),
        ),
      );

  @override
  Future<int> markFulizaPaid(
    int accountId, {
    required int walletMinor,
    required int owedMinor,
    required DateTime at,
    required String currency,
  }) => _add(
    _correction(
      accountId,
      differenceMinor: owedMinor,
      at: at,
      currency: currency,
      statedMinor: walletMinor,
      note: fulizaPaidNote,
    ),
    TrailAction.fulizaPaid,
  );

  @override
  Future<int> setBalance(
    int accountId, {
    required int statedMinor,
    required int differenceMinor,
    required DateTime at,
    required String currency,
    int? checkpointId,
  }) => _add(
    _correction(
      accountId,
      differenceMinor: differenceMinor,
      at: at,
      currency: currency,
      statedMinor: statedMinor,
    ),
    TrailAction.setBalance,
    checkpointId: checkpointId,
  );

  @override
  Future<int> addGapCorrection(
    int accountId, {
    required int differenceMinor,
    required DateTime at,
    required String currency,
    int? checkpointId,
  }) => _add(
    _correction(
      accountId,
      differenceMinor: differenceMinor,
      at: at,
      currency: currency,
    ),
    TrailAction.gapCorrection,
    checkpointId: checkpointId,
  );

  @override
  Future<void> undoCorrection(int id) => _db.transaction(() async {
    final row =
        await (_db.select(_db.transactions)..where(
              (t) =>
                  t.id.equals(id) &
                  t.kind.equalsValue(TransactionKind.correction),
            ))
            .getSingleOrNull();
    if (row == null) return;
    // The gap it answered, as the trail kept it when it was added.
    final added =
        await (_db.select(_db.correctionTrail)
              ..where((t) => t.transactionId.equals(id))
              ..orderBy([(t) => OrderingTerm.asc(t.id)])
              ..limit(1))
            .getSingleOrNull();
    if (await isSavingsEntry(_db, id)) {
      await keepInTrail(
        _db,
        row: row,
        action: TrailAction.undone,
        at: _clock(),
        checkpointId: added?.checkpointId,
        snapshot: jsonEncode(DeletedTransaction(row: row).toJson()),
      );
      await undoSavingsUpdate(_db, row.accountId, row.occurredAt);
      return;
    }
    final deleted = await TransactionEdits(
      _db,
      DriftTransactionsRepository(_db),
      clock: _clock,
    ).delete(id);
    await keepInTrail(
      _db,
      row: row,
      action: TrailAction.undone,
      at: _clock(),
      checkpointId: added?.checkpointId,
      snapshot: jsonEncode((deleted ?? DeletedTransaction(row: row)).toJson()),
    );
  });

  /// The ids in [table] whose `transaction_id` is [id].
  Future<List<int>> _pointingAt(String table, int id) async => [
    for (final row
        in await _db
            .customSelect(
              'SELECT id FROM $table WHERE transaction_id = ?',
              variables: [Variable.withInt(id)],
            )
            .get())
      row.read<int>('id'),
  ];

  Future<Set<int>> _tagsOf(int id) async => {
    for (final t in await (_db.select(
      _db.transactionTags,
    )..where((t) => t.transactionId.equals(id))).get())
      t.tagId,
  };

  @override
  Future<RemovedCopy?> removeCopy(int copyId, {required int keptId}) =>
      _db.transaction(() async {
        final copy = await (_db.select(
          _db.transactions,
        )..where((t) => t.id.equals(copyId))).getSingleOrNull();
        final kept = await (_db.select(
          _db.transactions,
        )..where((t) => t.id.equals(keptId))).getSingleOrNull();
        if (copy == null || kept == null) return null;
        // What moves to the row kept, so Undo can move exactly that back.
        final keptTags = await _tagsOf(keptId);
        final hashes = {?copy.messageHash, ?copy.twinMessageHash};
        final setAside = hashes.isEmpty
            ? const <String>{}
            : {
                for (final m
                    in await (_db.select(_db.evidence)..where(
                          (m) =>
                              m.kind.equals('set_aside') &
                              m.messageHash.isIn(hashes),
                        ))
                        .get())
                  m.messageHash!,
              };
        final removed = RemovedCopy(
          copyId: copyId,
          keptId: keptId,
          salePaymentIds: await _pointingAt('sale_payments', copyId),
          quickRecordIds: await _pointingAt('quick_records', copyId),
          tagIdsAdded: [
            for (final t in await _tagsOf(copyId))
              if (!keptTags.contains(t)) t,
          ],
          messagesSetAside: [
            for (final h in hashes)
              if (!setAside.contains(h)) h,
          ],
        );
        await _db.customStatement(
          'UPDATE sale_payments SET transaction_id = ? '
          'WHERE transaction_id = ?',
          [keptId, copyId],
        );
        // One payment settles one quick record: Undo puts back any left
        // waiting.
        await _db.customStatement(moveQuickRecordSql, [keptId, copyId]);
        await _db.customStatement(
          'INSERT OR IGNORE INTO transaction_tags (transaction_id, tag_id) '
          'SELECT ?, tag_id FROM transaction_tags WHERE transaction_id = ?',
          [keptId, copyId],
        );
        // The raw writes above tell no stream: what a payment settles moved
        // to the kept copy (DB-14).
        _db.notifyUpdates({
          TableUpdate.onTable(_db.salePayments, kind: UpdateKind.update),
          TableUpdate.onTable(_db.quickRecords, kind: UpdateKind.update),
          TableUpdate.onTable(_db.transactionTags, kind: UpdateKind.insert),
        });
        await setAsideMessagesOf(_db, [copyId]);
        await (_db.update(_db.transactions)
              ..where((t) => t.transferPairId.equals(copyId)))
            .write(const TransactionsCompanion(transferPairId: Value(null)));
        // Never silent (audit B10): Recently deleted and the trail keep it.
        await keepRemoved(
          _db,
          copy: copy,
          kept: kept,
          why: removedCopyWhy,
          action: TrailAction.copyRemoved,
          at: _clock(),
        );
        await (_db.delete(
          _db.transactions,
        )..where((t) => t.id.equals(copyId))).go();
        await syncSavingsAccounts(_db);
        return removed;
      });

  @override
  Future<bool> putBackCopy(RemovedCopy removed) => _db.transaction(() async {
    final copyId = removed.copyId;
    final keptId = removed.keptId;
    // Recently deleted's own restore: the same row, id, tags and links.
    final back = await TransactionEdits(
      _db,
      DriftTransactionsRepository(_db),
      clock: _clock,
    ).restoreDeleted(copyId);
    if (!back) return false;
    for (final (table, ids) in [
      ('sale_payments', removed.salePaymentIds),
      ('quick_records', removed.quickRecordIds),
    ]) {
      for (final id in ids) {
        // A record left waiting (see [moveQuickRecordSql]) comes back too.
        await _db.customStatement(
          'UPDATE $table SET transaction_id = ? '
          'WHERE id = ? AND (transaction_id = ? OR transaction_id IS NULL)',
          [copyId, id, keptId],
        );
      }
    }
    // Raw writes tell no stream (DB-14).
    _db.notifyUpdates({
      TableUpdate.onTable(_db.salePayments, kind: UpdateKind.update),
      TableUpdate.onTable(_db.quickRecords, kind: UpdateKind.update),
    });
    if (removed.tagIdsAdded.isNotEmpty) {
      await (_db.delete(_db.transactionTags)..where(
            (t) =>
                t.transactionId.equals(keptId) &
                t.tagId.isIn(removed.tagIdsAdded),
          ))
          .go();
    }
    if (removed.messagesSetAside.isNotEmpty) {
      await (_db.delete(
        _db.setAsideMessages,
      )..where((m) => m.messageHash.isIn(removed.messagesSetAside))).go();
    }
    final row = await (_db.select(
      _db.transactions,
    )..where((t) => t.id.equals(copyId))).getSingle();
    // The trail keeps the restore beside the removal (audit B10).
    await keepInTrail(
      _db,
      row: row,
      action: TrailAction.restored,
      at: _clock(),
      keptId: keptId,
    );
    await syncSavingsAccounts(_db);
    return true;
  });

  @override
  Future<int?> moveToAccount(int id, int accountId) =>
      _db.transaction(() async {
        if (await isSavingsEntry(_db, id)) return null;
        final row = await (_db.select(
          _db.transactions,
        )..where((t) => t.id.equals(id))).getSingleOrNull();
        if (row == null) return null;
        await (_db.update(_db.transactions)..where((t) => t.id.equals(id)))
            .write(TransactionsCompanion(accountId: Value(accountId)));
        await linkSavingsPayments(_db, [id]);
        return row.accountId;
      });

  @override
  Future<int> addAccount({
    required String name,
    required AccountType type,
    required String currency,
    required int balanceMinor,
    required DateTime at,
  }) => _db
      .into(_db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          currency: Value(currency),
          openingBalanceMinor: Value(balanceMinor),
          openingBalanceSource: const Value(BalanceSource.userSet),
          openingDate: at,
        ),
      );
}

final balancesRepositoryProvider = Provider<BalancesRepository>(
  (ref) => DriftBalancesRepository(
    ref.watch(appDatabaseProvider),
    clock: ref.watch(clockProvider),
  ),
);
