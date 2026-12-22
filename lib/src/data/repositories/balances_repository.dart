import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/time/clock.dart';
import '../../domain/ledger/fuliza_debt.dart' show fulizaPaidNote;
import '../database/app_database.dart';
import '../database/database_providers.dart';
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
  /// account the app keeps goes with it.
  Future<void> removeCopy(int copyId, {required int keptId});

  /// Moves transaction [id] to [accountId], whole. An entry on a savings
  /// account the app keeps stays there; a payment that has such an entry
  /// takes it along.
  Future<void> moveToAccount(int id, int accountId);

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

  @override
  Future<void> removeCopy(int copyId, {required int keptId}) =>
      _db.transaction(() async {
        final copy = await (_db.select(
          _db.transactions,
        )..where((t) => t.id.equals(copyId))).getSingleOrNull();
        final kept = await (_db.select(
          _db.transactions,
        )..where((t) => t.id.equals(keptId))).getSingleOrNull();
        if (copy == null || kept == null) return;
        for (final table in ['sale_payments', 'quick_records']) {
          await _db.customStatement(
            'UPDATE $table SET transaction_id = ? WHERE transaction_id = ?',
            [keptId, copyId],
          );
        }
        await _db.customStatement(
          'INSERT OR IGNORE INTO transaction_tags (transaction_id, tag_id) '
          'SELECT ?, tag_id FROM transaction_tags WHERE transaction_id = ?',
          [keptId, copyId],
        );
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
      });

  @override
  Future<void> moveToAccount(int id, int accountId) =>
      _db.transaction(() async {
        if (await isSavingsEntry(_db, id)) return;
        await (_db.update(_db.transactions)..where((t) => t.id.equals(id)))
            .write(TransactionsCompanion(accountId: Value(accountId)));
        await linkSavingsPayments(_db, [id]);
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
