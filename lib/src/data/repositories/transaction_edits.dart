import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/exact_rate.dart';
import '../../core/time/clock.dart';
import '../../domain/ledger/delete_impact.dart';
import '../../domain/ledger/edit_history.dart';
import '../../domain/ledger/ledger_role.dart';
import '../../domain/ledger/restore_outcome.dart';
import '../../domain/ledger/row_correction.dart';
import '../../domain/ledger/row_origin.dart';
import '../../domain/ledger/transaction_changes.dart';
import '../../domain/spaces/space_categories.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'balance_records_repository.dart' show balanceMeasure;
import 'correction_trail.dart';
import 'debts_repository.dart';
import 'hand_repayment_links.dart';
import 'loan_links_repository.dart';
import 'quiet_account_sides.dart';
import 'sacco_links.dart';
import 'savings_links.dart';
import 'tombstones.dart';
import 'transactions_repository.dart';

export '../../domain/ledger/restore_outcome.dart';

/// A transaction as it was just before Delete, with what pointed at it,
/// so that bringing it back puts back the same row, id, tags and links.
class DeletedTransaction {
  const DeletedTransaction({
    required this.row,
    this.tagIds = const [],
    this.etims = false,
    this.loan,
    this.loanPayments = const [],
    this.debt,
    this.debtInstalments = const [],
    this.paidLoan = const {},
    this.paidDebt = const [],
    this.reason,
    this.parts = const [],
    this.taxAllocations = const [],
    this.billAllocations = const [],
    this.leakage = const [],
    this.allocations = const [],
    this.copiesAtDelete,
  });

  /// What [toJson] wrote.
  factory DeletedTransaction.fromJson(Map<String, Object?> json) {
    Map<String, dynamic> map(Object? o) => (o! as Map).cast<String, dynamic>();
    List<Object?> list(Object? o) => (o as List?) ?? const [];
    return DeletedTransaction(
      row: TransactionRecord.fromJson(map(json['row'])),
      tagIds: [for (final t in list(json['tags'])) t! as int],
      etims: json['etims'] == true,
      loan: json['loan'] == null
          ? null
          : LentLoanRecord.fromJson(map(json['loan'])),
      loanPayments: [
        for (final p in list(json['payments']))
          LoanPaymentRecord.fromJson(map(p)),
      ],
      debt: json['debt'] == null
          ? null
          : DebtRecord.fromJson(map(json['debt'])),
      debtInstalments: [
        for (final i in list(json['instalments']))
          DebtInstalmentRecord.fromJson(map(i)),
      ],
      paidLoan: {
        for (final pair in list(json['paidLoan']).cast<List<Object?>>())
          pair[0]! as int: pair[1] as int?,
      },
      paidDebt: [for (final t in list(json['paidDebt'])) t! as int],
      reason: json['reason'] as String?,
      parts: [
        for (final p in list(json['parts']))
          TransactionPartRow.fromJson(map(p)),
      ],
      taxAllocations: [
        for (final a in list(json['tax']))
          TaxPaymentAllocation.fromJson(map(a)),
      ],
      billAllocations: [
        for (final a in list(json['bills'])) BillAllocation.fromJson(map(a)),
      ],
      leakage: [
        for (final a in list(json['leakage']))
          LeakageAssessmentRow.fromJson(map(a)),
      ],
      allocations: [
        for (final a in list(json['allocations']))
          MoneyAllocationRow.fromJson(map(a)),
      ],
      copiesAtDelete: switch (json['copies']) {
        final List<Object?> ids => [for (final id in ids) id! as int],
        _ => null,
      },
    );
  }

  /// The row itself, its own transfer partner and loan links included.
  final TransactionRecord row;
  final List<int> tagIds;

  /// Whether it had an eTIMS invoice (a business's cost).
  final bool etims;

  /// The loan made from it ("I lent this"), which Delete took back, and
  /// what was paid on it.
  final LentLoanRecord? loan;

  /// The family debt borrowed in it ("A loan to me"), which Delete took
  /// back, and its agreed instalments; what was paid on it is with
  /// [loanPayments].
  final DebtRecord? debt;
  final List<DebtInstalmentRecord> debtInstalments;
  final List<LoanPaymentRecord> loanPayments;

  /// Other transactions that paid back that loan, which lost the link,
  /// with the category it gave them.
  final Map<int, int?> paidLoan;

  /// Other transactions that paid that debt, which lost the link.
  final List<int> paidDebt;

  /// Why it was deleted, when the person gave a reason (the balance
  /// check's Delete asks for one), so the removal stays attributable.
  final String? reason;

  /// Version 110 (Phase 1, S4): what went with it and comes back with it:
  /// its split into parts, what it paid of a tax, the bills it was placed
  /// on, and leakage answers about it.
  final List<TransactionPartRow> parts;
  final List<TaxPaymentAllocation> taxAllocations;
  final List<BillAllocation> billAllocations;
  final List<LeakageAssessmentRow> leakage;

  /// What it was allocated to when deleted, kept as a record. The database
  /// keeps these, undone, without the key to the transaction; the records
  /// they came from allocate again when it comes back.
  final List<MoneyAllocationRow> allocations;

  /// Live copies of it (the same message, or the same code and amount on
  /// its account) when it was deleted, such as the row kept when a copy
  /// was removed. A copy not among them was read in since, and putting
  /// this back keeps that one instead (screen 4). Null in a snapshot from
  /// before, which is put back as it always was.
  final List<int>? copiesAtDelete;

  /// As Recently deleted keeps it.
  Map<String, Object?> toJson() => {
    'row': row.toJson(),
    'tags': tagIds,
    'etims': etims,
    'loan': loan?.toJson(),
    'payments': [for (final p in loanPayments) p.toJson()],
    'debt': debt?.toJson(),
    'instalments': [for (final i in debtInstalments) i.toJson()],
    'paidLoan': [
      for (final MapEntry(:key, :value) in paidLoan.entries) [key, value],
    ],
    'paidDebt': paidDebt,
    if (reason != null) 'reason': reason,
    'parts': [for (final p in parts) p.toJson()],
    'tax': [for (final a in taxAllocations) a.toJson()],
    'bills': [for (final a in billAllocations) a.toJson()],
    'leakage': [for (final a in leakage) a.toJson()],
    'allocations': [for (final a in allocations) a.toJson()],
    'copies': ?copiesAtDelete,
  };
}

/// How long Recently deleted keeps a deleted transaction.
const keptDeleted = Duration(days: 30);

/// A deleted transaction as Recently deleted lists it.
class KeptDeletion {
  const KeptDeletion(this.deleted, {required this.deletedAt});

  final DeletedTransaction deleted;
  final DateTime deletedAt;

  /// When it goes for good.
  DateTime get goesAt => deletedAt.add(keptDeleted);
}

/// How the record of an undo names the edit it undid, in its source
/// (Phase 2, L-10).
const undoSourcePrefix = 'undo:';

/// [r]'s values an edit can change (L-10).
EditSnapshot editSnapshotOf(TransactionRecord r) => EditSnapshot(
  accountId: r.accountId,
  occurredAt: r.occurredAt,
  amountMinor: r.amountMinor,
  currency: r.currency,
  direction: r.direction,
  name: r.counterpartyName,
  categoryId: r.categoryOverrideId,
  kind: r.kind,
  rateMicros: r.fxRateMicros,
  rateCurrency: r.fxRateCurrency,
);

/// Edit, Delete and Undo for transactions typed in by hand (decision
/// 0036). Each runs in one database transaction with everything that
/// keeps the books right: the journal reposts the accounts that changed
/// (its triggers mark them), own transfers are unmatched and matched
/// again, savings and SACCO mirrors follow, and a loan made from the row
/// follows it.
class TransactionEdits {
  TransactionEdits(this._db, this._transactions, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final TransactionsRepository _transactions;
  final DateTime Function() _clock;

  Future<TransactionRecord?> _row(int id) => (_db.select(
    _db.transactions,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  Future<bool> _any(String sql, int id) async =>
      (await _db
          .customSelect(sql, variables: [Variable.withInt(id)])
          .getSingleOrNull()) !=
      null;

  /// Transaction [id], what [rowOrigin] reads of it, and the role it
  /// counts as with nothing hidden; null once it is gone.
  /// [RowFacts.keptToOthers] is left to the caller, which knows the shared
  /// space's members and rule.
  Future<(TransactionRecord, RowFacts, LedgerRole)?> factsOf(int id) async {
    final row = await _row(id);
    if (row == null) return null;
    final account = await (_db.select(
      _db.accounts,
    )..where((a) => a.id.equals(row.accountId))).getSingle();
    final business =
        await _any(
          'SELECT 1 FROM sale_payments WHERE transaction_id = ?1 UNION ALL '
          'SELECT 1 FROM quick_records WHERE transaction_id = ?1 LIMIT 1',
          id,
        ) ||
        await _any(
          'SELECT 1 FROM transactions t JOIN categories c '
          'ON c.id = t.category_override_id WHERE t.id = ?1 '
          "AND t.source = 'manual' AND c.key = '${cashDifferenceSeed.key}'",
          id,
        );
    final entry = (await DriftTransactionsRepository(
      _db,
    ).ledgerEntries(from: _always, to: _never, ids: {id})).single;
    return (
      row,
      RowFacts(
        source: row.source,
        kind: row.kind,
        accountType: account.type,
        onSavingsApp: account.product != null,
        savingsEntry: await isSavingsEntry(_db, id),
        linkId: row.linkId,
        linkedSpaceId: row.linkedSpaceId,
        businessRecord: business,
        quietSide: isQuietSide(row.dedupeKey),
      ),
      roleOf(entry.copyWith(hiddenFromTotals: false)),
    );
  }

  static final _always = DateTime.utc(1970);
  static final _never = DateTime.utc(9999);

  /// Hides read transaction [id] from totals, or counts it again
  /// (decision 0036). Its account's balance, the balance check and its
  /// message stay as they are; the journal posts it against Left out of
  /// totals, and reading its message again leaves it alone.
  Future<void> setHidden(int id, {required bool hidden}) =>
      (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(hiddenFromTotals: Value(hidden)),
      );

  /// Whether [id] is a mirror the app keeps for a payment: an entry on a
  /// savings app, a SACCO's deposit, or the side written on an account that
  /// gets no messages. Those follow their payment.
  Future<bool> _isMirror(int id) async {
    if (await isSavingsEntry(_db, id)) return true;
    final key = (await _row(id))?.dedupeKey;
    return (key?.startsWith('sacco-') ?? false) || isQuietSide(key);
  }

  /// Saves [changes] over hand-added transaction [id]. Its tags stay. A
  /// new name lets its category be predicted again, unless the person
  /// chose one. A new amount, date, account or direction unmatches it from
  /// an own transfer and matches it again where it now fits; a loan made
  /// from it takes the new amount and date where they were copied from it.
  /// Returns false when it is gone.
  ///
  /// Its earlier values are kept in its edit history, with who changed it
  /// ([by]) and from where ([from]), so the edit can be undone ([undoEdit];
  /// Phase 1, S4).
  Future<bool> edit(
    int id,
    TransactionChanges changes, {
    String by = 'person',
    String from = 'transaction',
  }) => _db.transaction(() async {
    final old = await _row(id);
    if (old == null) return false;
    await _db
        .into(_db.transactionVersions)
        .insert(
          TransactionVersionsCompanion.insert(
            transactionId: id,
            before: jsonEncode(old.toJson()),
            changedBy: by,
            source: from,
            changedAt: _clock(),
          ),
        );
    return _write(old, changes);
  });

  /// [edit] without keeping a version: the write and what follows it.
  Future<bool> _write(TransactionRecord old, TransactionChanges changes) async {
    final id = old.id;
    final turned = old.direction != changes.direction;
    final moved =
        turned ||
        old.amountMinor != changes.amountMinor ||
        old.occurredAt != changes.occurredAt ||
        old.accountId != changes.accountId ||
        old.currency != changes.currency;
    final renamed =
        (old.counterpartyName ?? '') != (changes.counterpartyName ?? '');

    // A loan follows only money that still goes its way.
    if (turned || await leavesLoan(_db, old, changes.categoryId)) {
      await unlinkLoan(_db, id);
    } else {
      await _followLoan(old, changes);
    }

    final partner = old.transferPairId;
    final unmatch = moved && partner != null && !await _isMirror(partner);
    if (unmatch) {
      await (_db.update(_db.transactions)
            ..where((t) => t.transferPairId.equals(id)))
          .write(const TransactionsCompanion(transferPairId: Value(null)));
    }
    // Turned round, the side written for it on an account that gets no
    // messages is written again, the other way.
    final rewrite =
        turned &&
        partner != null &&
        isQuietSide((await _row(partner))?.dedupeKey);
    await (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
      TransactionsCompanion(
        accountId: Value(changes.accountId),
        occurredAt: Value(changes.occurredAt),
        amountMinor: Value(changes.amountMinor),
        currency: Value(changes.currency),
        direction: Value(changes.direction),
        counterpartyName: Value(changes.counterpartyName),
        categoryOverrideId: Value(changes.categoryId),
        // A kind says which way the money went, such as a Fuliza
        // repayment: turned round, it is plain money in or out, unless
        // the person chose one.
        kind: changes.kindChosen
            ? Value(changes.kind)
            : turned
            ? const Value(null)
            : const Value.absent(),
        // The rate the person got was for the old currency.
        fxRateMicros: old.currency != changes.currency
            ? const Value(null)
            : const Value.absent(),
        fxRateCurrency: old.currency != changes.currency
            ? const Value(null)
            : const Value.absent(),
        fxRateNum: old.currency != changes.currency
            ? const Value(null)
            : const Value.absent(),
        fxRateDen: old.currency != changes.currency
            ? const Value(null)
            : const Value.absent(),
        transferPairId: unmatch || rewrite
            ? const Value(null)
            : const Value.absent(),
        autoCategoryId: renamed ? const Value(null) : const Value.absent(),
        autoCategorySource: renamed ? const Value(null) : const Value.absent(),
        autoCategoryConfidence: renamed
            ? const Value(null)
            : const Value.absent(),
      ),
    );
    if (rewrite) await removeQuietSides(_db, [id]);
    await linkSavingsPayments(_db, [id]);
    await syncSaccos(_db, transactionIds: [id]);
    await writeQuietSide(_db, id);
    if (unmatch || (moved && old.transferAccountId != null)) {
      final (from, to) = old.occurredAt.isBefore(changes.occurredAt)
          ? (old.occurredAt, changes.occurredAt)
          : (changes.occurredAt, old.occurredAt);
      await _transactions.pairOwnTransfers(
        from: from,
        to: to.add(const Duration(seconds: 1)),
      );
    }
    return true;
  }

  /// Corrects what row [id], read from a message or a statement, really is
  /// (Phase 1, screen 5; D-11): money out, money in, or an own move to or
  /// from another account, and its category. The message's amount, date,
  /// account and code stay. The row as it was is kept in its edit history,
  /// so [undoEdit] takes the correction back. Returns false when it is
  /// gone, or an own move names no other account.
  Future<bool> correct(int id, RowCorrection correction) =>
      _db.transaction(() async {
        final old = await _row(id);
        if (old == null) return false;
        final own = correction.type == RowType.ownMove;
        final other = correction.otherAccountId;
        if (own && (other == null || other == old.accountId)) return false;
        await _db
            .into(_db.transactionVersions)
            .insert(
              TransactionVersionsCompanion.insert(
                transactionId: id,
                before: jsonEncode(old.toJson()),
                changedBy: 'person',
                source: 'correction',
                changedAt: _clock(),
              ),
            );
        // No longer an own move: its pair is declined, as Not the same
        // move does, and the account it named is let go.
        if (!own && old.transferPairId != null) {
          await _transactions.unmatch(id);
        }
        if (!own && old.transferAccountId != null) {
          await _transactions.setTransferAccount(id, null);
        }
        await _write(
          (await _row(id))!,
          TransactionChanges(
            accountId: old.accountId,
            occurredAt: old.occurredAt,
            amountMinor: old.amountMinor,
            currency: old.currency,
            direction: switch (correction.type) {
              RowType.moneyOut => TransactionDirection.outflow,
              RowType.moneyIn => TransactionDirection.inflow,
              RowType.ownMove => old.direction,
            },
            counterpartyName: old.counterpartyName,
            categoryId: own ? null : correction.categoryId,
          ),
        );
        if (own) await _transactions.setTransferAccount(id, other);
        return true;
      });

  /// Row [id] as it was first read, before any edit or correction: the
  /// earliest kept version, else the row as it is.
  Future<TransactionRecord?> asRead(int id) async {
    final first =
        await (_db.select(_db.transactionVersions)
              ..where((v) => v.transactionId.equals(id))
              ..orderBy([
                (v) => OrderingTerm.asc(v.changedAt),
                (v) => OrderingTerm.asc(v.id),
              ])
              ..limit(1))
            .getSingleOrNull();
    if (first == null) return _row(id);
    return TransactionRecord.fromJson(
      (jsonDecode(first.before) as Map).cast<String, Object?>(),
    );
  }

  /// [id]'s edits not undone, newest first (Phase 1, S4).
  Future<List<TransactionVersion>> historyOf(int id) =>
      (_db.select(_db.transactionVersions)
            ..where((v) => v.transactionId.equals(id) & v.undoneAt.isNull())
            ..orderBy([
              (v) => OrderingTerm.desc(v.changedAt),
              (v) => OrderingTerm.desc(v.id),
            ]))
          .get();

  /// Clearing a date range (Profile › Spaces): each of [ids] goes to
  /// Recently deleted with its full snapshot, as Delete keeps it, for 30
  /// days (owner, 29 Dec 2026), never straight out. The person chose the
  /// range, so nothing is refused; an own move with both sides cleared
  /// comes back as a pair. Savings and SACCO mirrors follow once, at the
  /// end.
  Future<void> clearAll(
    List<int> ids, {
    String? reason,
  }) => _db.transaction(() async {
    final rows = <TransactionRecord>[];
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
      rows.addAll(
        await (_db.select(
          _db.transactions,
        )..where((t) => t.id.isIn(chunk))).get(),
      );
    }
    final cleared = {for (final r in rows) r.id};
    // A side written for an account that gets no messages goes with
    // its payment, as on Delete, and is written again on restore.
    final derived = {
      for (final r in rows)
        if (isQuietSide(r.dedupeKey) &&
            r.source == TransactionSource.manual &&
            cleared.contains(r.transferPairId))
          r.id,
    };
    final pairOf = {for (final r in rows) r.id: r.transferPairId};
    for (final r in rows) {
      if (derived.contains(r.id)) continue;
      // Re-read: clearing its other side already let go of the pair.
      final row = await _row(r.id);
      if (row == null) continue;
      final pair = pairOf[r.id];
      await _deleteOne(
        row,
        reason,
        'person',
        'clear_range',
        pairedWith:
            pair != null && cleared.contains(pair) && !derived.contains(pair)
            ? pair
            : null,
        sync: false,
      );
    }
    if (cleared.isEmpty) return;
    await removeQuietSides(_db, cleared);
    await syncSavingsAccounts(_db);
    await syncSaccos(_db, transactionIds: cleared);
  });

  /// Undoes [id]'s latest edit not undone: its earlier amount, date,
  /// account, direction, name, category, type, rate and predicted category
  /// come back, and what follows an edit (transfers, loans, savings, the
  /// journal's reversal) follows again. The version is kept, marked undone.
  /// Returns false when there is nothing to undo or it is gone.
  Future<bool> undoEdit(int id) => _db.transaction(() async {
    final latest = (await historyOf(id)).firstOrNull;
    final now = await _row(id);
    if (latest == null || now == null) return false;
    final was = TransactionRecord.fromJson(
      (jsonDecode(latest.before) as Map).cast<String, Object?>(),
    );
    await _write(
      now,
      TransactionChanges(
        accountId: was.accountId,
        occurredAt: was.occurredAt,
        amountMinor: was.amountMinor,
        currency: was.currency,
        direction: was.direction,
        counterpartyName: was.counterpartyName,
        categoryId: was.categoryOverrideId,
        kind: was.kind,
        kindChosen: true,
      ),
    );
    await (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
      TransactionsCompanion(
        fxRateMicros: Value(was.fxRateMicros),
        fxRateCurrency: Value(was.fxRateCurrency),
        fxRateNum: Value(was.fxRateNum),
        fxRateDen: Value(was.fxRateDen),
        autoCategoryId: Value(was.autoCategoryId),
        autoCategorySource: Value(was.autoCategorySource),
        autoCategoryConfidence: Value(was.autoCategoryConfidence),
      ),
    );
    // A correction's own move, or the pair it declined, comes back too.
    final after = (await _row(id))!;
    if (after.transferAccountId != was.transferAccountId) {
      await _transactions.setTransferAccount(id, was.transferAccountId);
    }
    if (was.transferPairId case final pair?
        when (await _row(id))!.transferPairId == null) {
      final partner = await _row(pair);
      if (partner != null && partner.transferPairId == null) {
        final out = was.direction == TransactionDirection.outflow;
        await _transactions.match(out ? id : pair, out ? pair : id);
      }
    }
    // What the edit made is kept, so its history can show it (Phase 2,
    // L-10): a record of the undo, itself never undone and never in
    // [historyOf].
    final at = _clock();
    await _db
        .into(_db.transactionVersions)
        .insert(
          TransactionVersionsCompanion.insert(
            transactionId: id,
            before: jsonEncode(now.toJson()),
            changedBy: 'person',
            source: '$undoSourcePrefix${latest.id}',
            changedAt: at,
            undoneAt: Value(at),
          ),
        );
    await (_db.update(_db.transactionVersions)
          ..where((v) => v.id.equals(latest.id)))
        .write(TransactionVersionsCompanion(undoneAt: Value(at)));
    return true;
  });

  /// Row [id] as it is and every version kept of it, undone ones and the
  /// records of undos too, for its edit history (Phase 2, L-10); null once
  /// it is gone.
  Future<(TransactionRecord, List<KeptVersion>)?> editHistory(int id) async {
    final now = await _row(id);
    if (now == null) return null;
    final versions = await (_db.select(
      _db.transactionVersions,
    )..where((v) => v.transactionId.equals(id))).get();
    return (
      now,
      [
        for (final v in versions)
          (
            id: v.id,
            at: v.changedAt,
            by: v.changedBy,
            source: v.source,
            before: editSnapshotOf(
              TransactionRecord.fromJson(
                (jsonDecode(v.before) as Map).cast<String, Object?>(),
              ),
            ),
            undone: v.undoneAt != null,
            undoes: v.source.startsWith(undoSourcePrefix)
                ? int.tryParse(v.source.substring(undoSourcePrefix.length))
                : null,
          ),
      ],
    );
  }

  /// "Restore earlier value" (Phase 2, L-10): [fields] of row [id] go back
  /// to what they were before version [versionId], the rest as they are
  /// now, through Edit, so the restore is an edit of its own, kept in the
  /// history and undone like any other. Returns false when either is gone.
  Future<bool> restoreEarlier(
    int id,
    int versionId,
    Set<EditField> fields,
  ) async {
    final version = await (_db.select(
      _db.transactionVersions,
    )..where((v) => v.id.equals(versionId))).getSingleOrNull();
    final now = await _row(id);
    if (version == null || now == null || version.transactionId != id) {
      return false;
    }
    final was = TransactionRecord.fromJson(
      (jsonDecode(version.before) as Map).cast<String, Object?>(),
    );
    T pick<T>(EditField field, T before, T current) =>
        fields.contains(field) ? before : current;
    final amount = fields.contains(EditField.amount);
    final type = fields.contains(EditField.type);
    return edit(
      id,
      TransactionChanges(
        accountId: pick(EditField.account, was.accountId, now.accountId),
        occurredAt: pick(EditField.date, was.occurredAt, now.occurredAt),
        amountMinor: amount ? was.amountMinor : now.amountMinor,
        currency: amount ? was.currency : now.currency,
        direction: pick(EditField.direction, was.direction, now.direction),
        counterpartyName: pick(
          EditField.name,
          was.counterpartyName,
          now.counterpartyName,
        ),
        categoryId: pick(
          EditField.category,
          was.categoryOverrideId,
          now.categoryOverrideId,
        ),
        kind: type ? was.kind : now.kind,
        kindChosen: type,
      ),
      from: 'history',
    );
  }

  /// "Same payment" on a card payment [cardId] in another currency and its
  /// account's debit [debitId], when no rate was kept for their day so their
  /// amounts could not be checked (Phase 2, L-9). The card payment stays,
  /// with the rate the person got kept on it exactly: the debit's amount
  /// over the card's, as a merge of card twins keeps it, so it counts as
  /// the debit's amount to the cent. The debit goes to Recently deleted.
  /// The card payment as it was is kept in its edit history, so [undoEdit]
  /// takes the rate back. Returns the deleted debit, or null when either is
  /// gone or they are not such a pair.
  Future<DeletedTransaction?> sameCardPayment(int cardId, int debitId) =>
      _db.transaction(() async {
        final card = await _row(cardId);
        final debit = await _row(debitId);
        if (card == null ||
            debit == null ||
            card.accountId != debit.accountId ||
            card.direction != TransactionDirection.outflow ||
            debit.direction != TransactionDirection.outflow ||
            card.fxRateMicros != null) {
          return null;
        }
        final account = await (_db.select(
          _db.accounts,
        )..where((a) => a.id.equals(card.accountId))).getSingle();
        if (card.currency == account.currency ||
            debit.currency != account.currency) {
          return null;
        }
        final rate = ExactRate.fromAmounts(
          fromMinor: debit.amountMinor,
          fromCurrency: account.currency,
          toMinor: card.amountMinor,
          toCurrency: card.currency,
        );
        if (rate == null) return null;
        await _db
            .into(_db.transactionVersions)
            .insert(
              TransactionVersionsCompanion.insert(
                transactionId: cardId,
                before: jsonEncode(card.toJson()),
                changedBy: 'person',
                source: 'same_payment',
                changedAt: _clock(),
              ),
            );
        await (_db.update(
          _db.transactions,
        )..where((t) => t.id.equals(cardId))).write(
          TransactionsCompanion(
            fxRateCurrency: Value(account.currency),
            fxRateMicros: Value(rate.micros),
            fxRateNum: Value(rate.numerator),
            fxRateDen: Value(rate.denominator),
          ),
        );
        return delete(
          debitId,
          reason: 'The same payment as a card payment',
          from: 'same_payment',
        );
      });

  /// A loan lent in [old] ("I lent this"), or a family debt borrowed in it
  /// ("A loan to me"), copied its amount and date: what still matches
  /// them takes [changes]'.
  Future<void> _followLoan(
    TransactionRecord old,
    TransactionChanges changes,
  ) async {
    final out = old.direction == TransactionDirection.outflow;
    if (old.lentLoanId case final loanId? when out) {
      final loan = await (_db.select(
        _db.lentLoans,
      )..where((l) => l.id.equals(loanId))).getSingleOrNull();
      if (loan == null) return;
      final sameDay =
          CalendarDate.local(loan.lentOn) == CalendarDate.local(old.occurredAt);
      await (_db.update(
        _db.lentLoans,
      )..where((l) => l.id.equals(loanId))).write(
        LentLoansCompanion(
          amountMinor: loan.amountMinor == old.amountMinor
              ? Value(changes.amountMinor)
              : const Value.absent(),
          lentOn: sameDay
              ? Value(CalendarDate.local(changes.occurredAt).startInstant)
              : const Value.absent(),
          currency: Value(changes.currency),
        ),
      );
    }
    if (old.debtId case final debtId? when !out) {
      await (_db.update(_db.debts)..where(
            (d) =>
                d.id.equals(debtId) &
                d.isFormal.not() &
                d.startingBalanceMinor.equals(old.amountMinor),
          ))
          .write(
            DebtsCompanion(
              startingBalanceMinor: Value(changes.amountMinor),
              currency: Value(changes.currency),
            ),
          );
    }
  }

  /// What deleting [id] changes beyond its own account, or the record that
  /// holds it (Phase 1, screen 3; D-13); null when it is gone.
  Future<DeleteImpact?> impactOf(int id) async {
    final row = await _row(id);
    if (row == null) return null;
    final hold = await _holdOf(id);
    if (hold != null) return DeleteImpact(hold: hold);
    OtherSide? otherSide;
    if (row.transferPairId case final pair?) {
      final other = await _row(pair);
      if (other != null && !await _isMirror(pair)) {
        final account = await (_db.select(
          _db.accounts,
        )..where((a) => a.id.equals(other.accountId))).getSingle();
        otherSide = OtherSide(
          id: other.id,
          accountName: account.name,
          amountMinor: other.amountMinor,
          currency: other.currency,
          outflow: other.direction == TransactionDirection.outflow,
        );
      }
    }
    return DeleteImpact(
      otherSide: otherSide,
      owed: await _owedChange(row),
      taxPaid: await _any(
        'SELECT 1 FROM tax_payment_allocations WHERE transaction_id = ?1',
        id,
      ),
      billsPlaced: (await (_db.select(
        _db.billAllocations,
      )..where((a) => a.transactionId.equals(id))).get()).length,
    );
  }

  /// The record that holds [id] (D-13): a live payment on an invoice, a
  /// client's receipt or a client's credit; or a reimbursable expense it
  /// paid the supplier for (D-16).
  Future<DeleteHold?> _holdOf(int id) async {
    final paid = await _db
        .customSelect(
          'SELECT p.invoice_id, i.number, c.name FROM invoice_payments p '
          'JOIN invoices i ON i.id = p.invoice_id '
          'LEFT JOIN clients c ON c.id = i.client_id '
          'WHERE p.transaction_id = ?1 AND p.reverses_id IS NULL AND NOT '
          'EXISTS (SELECT 1 FROM invoice_payments r WHERE r.reverses_id = '
          'p.id) LIMIT 1',
          variables: [Variable.withInt(id)],
        )
        .getSingleOrNull();
    if (paid != null) {
      return DeleteHold(
        HeldBy.invoicePayment,
        recordId: paid.read<int>('invoice_id'),
        label: paid.read<String>('number'),
        party: paid.readNullable<String>('name'),
      );
    }
    final receipt = await _db
        .customSelect(
          'SELECT r.id, c.name FROM client_receipts r JOIN clients c ON '
          'c.id = r.client_id WHERE r.transaction_id = ?1 LIMIT 1',
          variables: [Variable.withInt(id)],
        )
        .getSingleOrNull();
    if (receipt != null) {
      return DeleteHold(
        HeldBy.clientReceipt,
        recordId: receipt.read<int>('id'),
        party: receipt.read<String>('name'),
      );
    }
    final credit = await _db
        .customSelect(
          'SELECT k.id, c.name FROM client_credits k JOIN clients c ON '
          'c.id = k.client_id WHERE k.transaction_id = ?1 AND k.reverses_id '
          'IS NULL AND NOT EXISTS (SELECT 1 FROM client_credits r WHERE '
          'r.reverses_id = k.id) LIMIT 1',
          variables: [Variable.withInt(id)],
        )
        .getSingleOrNull();
    if (credit != null) {
      return DeleteHold(
        HeldBy.clientCredit,
        recordId: credit.read<int>('id'),
        party: credit.read<String>('name'),
      );
    }
    final expense = await _db
        .customSelect(
          'SELECT x.id, x.supplier, c.name FROM reimbursable_expenses x '
          'LEFT JOIN clients c ON c.id = x.client_id '
          'WHERE x.transaction_id = ?1 ORDER BY x.id LIMIT 1',
          variables: [Variable.withInt(id)],
        )
        .getSingleOrNull();
    if (expense != null) {
      return DeleteHold(
        HeldBy.reimbursableExpense,
        recordId: expense.read<int>('id'),
        label: expense.read<String>('supplier'),
        party: expense.readNullable<String>('name'),
      );
    }
    return null;
  }

  /// What is owed on the debt [row] repaid, now and once it is deleted:
  /// read from Debts as it would be after the delete, which is then rolled
  /// back, so the figure is the one Debts will show.
  Future<OwedChange?> _owedChange(TransactionRecord row) async {
    final debtId = row.debtId;
    if (debtId == null || row.direction != TransactionDirection.outflow) {
      return null;
    }
    final debts = DriftDebtsRepository(_db);
    final today = CalendarDate.local(_clock());
    Future<int?> owed() async {
      for (final d in await debts.debts(today: today)) {
        if (d.id == debtId) return d.balanceMinor;
      }
      return null;
    }

    final before = await owed();
    if (before == null) return null;
    int? after;
    try {
      await _db.transaction(() async {
        await delete(row.id, by: 'preview');
        after = await owed();
        throw const _WhatIf();
      });
    } on _WhatIf {
      // Rolled back: nothing was deleted.
    }
    final debt = await (_db.select(
      _db.debts,
    )..where((d) => d.id.equals(debtId))).getSingle();
    if (after == null || after == before) return null;
    return OwedChange(
      lender: debt.lender,
      beforeMinor: before,
      afterMinor: after!,
      currency: debt.currency,
    );
  }

  /// Deletes hand-added transaction [id]: its tags go with it, a loan made
  /// from it is taken back as Unlink does, and the other side of an own
  /// transfer is left on its own as "Remove the copy" leaves it. Returns
  /// what it was, for [restore]; null when it is gone already.
  ///
  /// [reason], when given, is kept with it and shown in Recently deleted;
  /// so are who deleted it ([by]: `person`, or the app step) and from where
  /// ([from]). Its split, tax allocations, bill placements and leakage
  /// answers are kept with it and come back with it (Phase 1, S4).
  ///
  /// With [otherSide], the other side of its own transfer goes with it,
  /// kept in Recently deleted beside it, and they come back together.
  /// Throws [DeleteRefused], changing nothing, when an invoice payment, a
  /// client's receipt or credit holds it (D-13).
  Future<DeletedTransaction?> delete(
    int id, {
    String? reason,
    String by = 'person',
    String from = 'transaction',
    bool otherSide = false,
  }) => _db.transaction(() async {
    final row = await _row(id);
    if (row == null) return null;
    if (await _holdOf(id) case final hold?) throw DeleteRefused(hold);
    final pair = row.transferPairId;
    if (otherSide && pair != null && !await _isMirror(pair)) {
      if (await _holdOf(pair) case final hold?) throw DeleteRefused(hold);
      final deleted = await _deleteOne(row, reason, by, from);
      await _deleteOne((await _row(pair))!, reason, by, from, pairedWith: id);
      return deleted;
    }
    return _deleteOne(row, reason, by, from);
  });

  /// "Not a transaction" (D-11; screen 5): row [id], read from a message or
  /// a statement, holds no money. It goes to Recently deleted for 30 days
  /// ([notTransactionReason], from `not_a_transaction`), and its tombstone
  /// stops a rescan reading it again. The message stays as evidence: the
  /// balance it printed is kept as an `enquiry` observation by its message
  /// hash, with no transaction (S6), and outlives the purge; restoring the
  /// row takes it away again. Throws [DeleteRefused], changing nothing,
  /// as [delete] does (D-13).
  Future<DeletedTransaction?> notATransaction(int id) =>
      _db.transaction(() async {
        final row = await _row(id);
        if (row == null) return null;
        if (await _holdOf(id) case final hold?) throw DeleteRefused(hold);
        final balance = row.balanceAfterMinor;
        final hash = row.messageHash;
        if (balance != null && hash != null && !await _keptEnquiry(hash)) {
          final account = await (_db.select(
            _db.accounts,
          )..where((a) => a.id.equals(row.accountId))).getSingle();
          await _db
              .into(_db.balanceObservations)
              .insert(
                BalanceObservationsCompanion.insert(
                  accountId: Value(row.accountId),
                  at: row.occurredAt,
                  balanceMinor: balance,
                  currency: account.currency,
                  kind: 'enquiry',
                  recordedAt: _clock(),
                  messageHash: Value(hash),
                ),
              );
        }
        return _deleteOne(
          row,
          notTransactionReason,
          'person',
          'not_a_transaction',
        );
      });

  Future<bool> _keptEnquiry(String hash) async =>
      (await (_db.select(_db.balanceObservations)..where(
                (o) =>
                    o.kind.equals('enquiry') &
                    o.measure.equals(balanceMeasure) &
                    o.messageHash.equals(hash),
              ))
              .get())
          .isNotEmpty;

  /// [delete] for one row. [pairedWith], for the other side deleted with
  /// it, is kept as its transfer so they come back paired.
  Future<DeletedTransaction> _deleteOne(
    TransactionRecord row,
    String? reason,
    String by,
    String from, {
    int? pairedWith,
    bool sync = true,
  }) async {
    final id = row.id;
    final tags = [
      for (final t in await (_db.select(
        _db.transactionTags,
      )..where((t) => t.transactionId.equals(id))).get())
        t.tagId,
    ];
    final etims = await _any(
      'SELECT 1 FROM etims_costs WHERE transaction_id = ?1',
      id,
    );
    final out = row.direction == TransactionDirection.outflow;
    final loan = row.lentLoanId == null || !out
        ? null
        : await (_db.select(
            _db.lentLoans,
          )..where((l) => l.id.equals(row.lentLoanId!))).getSingleOrNull();
    final debt = row.debtId == null || out
        ? null
        : await (_db.select(_db.debts)
                ..where((d) => d.id.equals(row.debtId!) & d.isFormal.not()))
              .getSingleOrNull();
    final payments =
        await (_db.select(_db.loanPayments)..where(
              (p) => loan == null
                  ? const Constant(false)
                  : p.lentLoanId.equals(loan.id),
            ))
            .get();
    final debtPayments =
        await (_db.select(_db.loanPayments)..where(
              (p) => debt == null
                  ? const Constant(false)
                  : p.debtId.equals(debt.id),
            ))
            .get();
    final instalments =
        await (_db.select(_db.debtInstalments)..where(
              (i) => debt == null
                  ? const Constant(false)
                  : i.debtId.equals(debt.id),
            ))
            .get();
    final paidLoan = loan == null
        ? const <int, int?>{}
        : {
            for (final t
                in await (_db.select(_db.transactions)..where(
                      (t) =>
                          t.lentLoanId.equals(loan.id) & t.id.equals(id).not(),
                    ))
                    .get())
              t.id: t.categoryOverrideId,
          };
    final paidDebt = debt == null
        ? const <int>[]
        : [
            for (final t
                in await (_db.select(_db.transactions)..where(
                      (t) => t.debtId.equals(debt.id) & t.id.equals(id).not(),
                    ))
                    .get())
              t.id,
          ];

    final parts = await (_db.select(
      _db.transactionParts,
    )..where((p) => p.transactionId.equals(id))).get();
    final tax = await (_db.select(
      _db.taxPaymentAllocations,
    )..where((a) => a.transactionId.equals(id))).get();
    final bills = await (_db.select(
      _db.billAllocations,
    )..where((a) => a.transactionId.equals(id))).get();
    final leakage = await (_db.select(
      _db.leakageAssessments,
    )..where((a) => a.transactionId.equals(id))).get();
    final allocations = await (_db.select(
      _db.moneyAllocations,
    )..where((a) => a.transactionId.equals(id))).get();

    final copies = await _copiesOf(row);
    await unlinkLoan(_db, id);
    await (_db.update(_db.transactions)
          ..where((t) => t.transferPairId.equals(id)))
        .write(const TransactionsCompanion(transferPairId: Value(null)));
    await (_db.delete(_db.transactions)..where((t) => t.id.equals(id))).go();
    // A mirror on a savings app or a SACCO goes with its payment, and so
    // does the side written for it on an account that gets no messages.
    if (sync) {
      await removeQuietSides(_db, [id]);
      await syncSavingsAccounts(_db);
      await syncSaccos(_db, transactionIds: [id]);
    }
    final deleted = DeletedTransaction(
      row: pairedWith == null
          ? row
          : row.copyWith(transferPairId: Value(pairedWith)),
      tagIds: tags,
      etims: etims,
      loan: loan,
      debt: debt,
      debtInstalments: instalments,
      loanPayments: [...payments, ...debtPayments],
      paidLoan: paidLoan,
      paidDebt: paidDebt,
      reason: reason,
      parts: parts,
      taxAllocations: tax,
      billAllocations: bills,
      leakage: leakage,
      allocations: allocations,
      copiesAtDelete: copies,
    );
    // Never read back in from its message or statement line (A13).
    await keepTombstone(_db, row, at: _clock());
    // Kept for Recently deleted.
    await _db
        .into(_db.deletedTransactions)
        .insertOnConflictUpdate(
          DeletedTransactionsCompanion.insert(
            transactionId: Value(id),
            occurredAt: row.occurredAt,
            deletedAt: _clock(),
            snapshot: jsonEncode(deleted.toJson()),
            deletedBy: Value(by),
            source: Value(from),
            restoredAt: const Value(null),
          ),
        );
    return deleted;
  }

  /// What Recently deleted keeps, newest deletion first.
  /// Read from the one evidence record (D1), refreshed by each write to
  /// `deleted_transactions`, which is still written beside it.
  Stream<List<KeptDeletion>> watchDeleted() => _db
      .customSelect(
        'SELECT e.snapshot_json, e.recorded_at FROM evidence e JOIN '
        'deleted_transactions d ON d.transaction_id = e.transaction_id '
        "WHERE e.kind = 'deleted' AND d.restored_at IS NULL "
        'ORDER BY e.recorded_at DESC, e.transaction_id DESC',
        readsFrom: {_db.deletedTransactions, _db.evidence},
      )
      .watch()
      .map(
        (rows) => [
          for (final r in rows)
            KeptDeletion(
              DeletedTransaction.fromJson(
                (jsonDecode(r.read<String>('snapshot_json')) as Map)
                    .cast<String, Object?>(),
              ),
              deletedAt: r.read<DateTime>('recorded_at'),
            ),
        ],
      );

  /// Puts back what Recently deleted kept of transaction [id] (see
  /// [restore]). Returns false when it cannot.
  Future<bool> restoreDeleted(int id) async =>
      (await restoreDeletedWithConflicts(id)).restored;

  /// [restoreDeleted], saying what did not come back as it was.
  Future<RestoreOutcome> restoreDeletedWithConflicts(int id) =>
      _db.transaction(() async {
        final kept = await _kept(id);
        if (kept == null) return const RestoreOutcome(restored: false);
        return restoreWithConflicts(kept);
      });

  /// Puts back each of [ids] from Recently deleted, one at a time; what
  /// cannot come back stays there. Returns each one's outcome. The other
  /// side of an own move, brought back with the first, shares its outcome.
  Future<Map<int, RestoreOutcome>> restoreAll(Iterable<int> ids) async {
    final outcomes = <int, RestoreOutcome>{};
    for (final id in ids) {
      if (outcomes.containsKey(id)) continue;
      final pair = (await _kept(id))?.row.transferPairId;
      final pairWaits = pair != null && await _kept(pair) != null;
      outcomes[id] = await restoreDeletedWithConflicts(id);
      if (pairWaits &&
          outcomes[id]!.restored &&
          await _kept(pair) == null &&
          await _row(pair) != null) {
        outcomes.putIfAbsent(pair, () => outcomes[id]!);
      }
    }
    return outcomes;
  }

  Future<DeletedTransaction?> _kept(int id) async {
    final kept =
        await (_db.select(
              _db.deletedTransactions,
            )..where((d) => d.transactionId.equals(id) & d.restoredAt.isNull()))
            .getSingleOrNull();
    if (kept == null) return null;
    return DeletedTransaction.fromJson(
      (jsonDecode(kept.snapshot) as Map).cast<String, Object?>(),
    );
  }

  /// Lets go of what Recently deleted keeps of [ids], for good: "Delete
  /// now". As at the end of [keptDeleted], each keeps only a tombstone of
  /// its message hashes, account, day and code hashed, so it is never read
  /// back in (Phase 1, D-12), and its edit history goes.
  Future<void> forget(Iterable<int> ids) => _db.transaction(() async {
    final list = ids.toList();
    if (list.isEmpty) return;
    for (final id in list) {
      await purgeTombstone(_db, id, at: _clock());
    }
    await (_db.delete(
      _db.transactionVersions,
    )..where((v) => v.transactionId.isIn(list))).go();
    await (_db.delete(
      _db.deletedTransactions,
    )..where((d) => d.transactionId.isIn(list) & d.restoredAt.isNull())).go();
  });

  /// [forget]s every deletion older than [keptDeleted] (Phase 1, S4; run
  /// by the ledger's jobs, not only when Recently deleted is read). Returns
  /// how many.
  Future<int> forgetOld() async {
    final old =
        await (_db.select(_db.deletedTransactions)..where(
              (d) =>
                  d.restoredAt.isNull() &
                  d.deletedAt.isSmallerThanValue(
                    _clock().subtract(keptDeleted),
                  ),
            ))
            .get();
    await forget([for (final d in old) d.transactionId]);
    return old.length;
  }

  /// Live rows that are copies of [was]: the same message, or the same
  /// code, amount and direction on the same account.
  Future<List<int>> _copiesOf(TransactionRecord was) async {
    final hash = was.messageHash;
    final code = was.receiptNo;
    final byHash = hash != null && hash.isNotEmpty;
    final byCode = code != null && code.isNotEmpty;
    if (!byHash && !byCode) return const [];
    return (_db.selectOnly(_db.transactions)
          ..addColumns([_db.transactions.id])
          ..where(
            _db.transactions.id.equals(was.id).not() &
                ((byHash
                        ? _db.transactions.messageHash.equals(hash)
                        : const Constant(false)) |
                    (byCode
                        ? _db.transactions.accountId.equals(was.accountId) &
                              _db.transactions.receiptNo.equals(code) &
                              _db.transactions.amountMinor.equals(
                                was.amountMinor,
                              ) &
                              _db.transactions.direction.equalsValue(
                                was.direction,
                              )
                        : const Constant(false))),
          ))
        .map((r) => r.read(_db.transactions.id)!)
        .get();
  }

  /// A copy of [deleted] read in since it was deleted, or null.
  Future<int?> _copySince(DeletedTransaction deleted) async {
    final before = deleted.copiesAtDelete;
    if (before == null) return null;
    for (final id in await _copiesOf(deleted.row)) {
      if (!before.contains(id)) return id;
    }
    return null;
  }

  /// What would not come back as it was if [deleted] were put back now,
  /// for Recently deleted to flag before anything is guessed (screen 4).
  Future<Set<RestoreConflict>> conflictsOf(DeletedTransaction deleted) async {
    final was = deleted.row;
    if (!await _any('SELECT 1 FROM accounts WHERE id = ?1', was.accountId)) {
      return {RestoreConflict.accountGone};
    }
    if (await _copySince(deleted) != null) {
      return {RestoreConflict.copyKept};
    }
    final pair = was.transferPairId;
    if (pair != null) {
      final partner = await _row(pair);
      if (partner != null &&
          partner.transferPairId != null &&
          partner.transferPairId != was.id) {
        return {RestoreConflict.transferTaken};
      }
    }
    return const {};
  }

  /// Puts back [deleted] as it was: the same id, tags and links, where
  /// what they point at is still there. Returns false when it cannot come
  /// back: it is back already, or its account is gone.
  Future<bool> restore(DeletedTransaction deleted) async =>
      (await restoreWithConflicts(deleted)).restored;

  /// [restore], saying what did not come back as it was (Phase 1, S4).
  Future<RestoreOutcome> restoreWithConflicts(
    DeletedTransaction deleted,
  ) => _db.transaction(() async {
    final was = deleted.row;
    if (await _row(was.id) != null) {
      return const RestoreOutcome(restored: false);
    }
    final conflicts = <RestoreConflict>{};
    Future<bool> has(String table, int? id) async =>
        id != null && await _any('SELECT 1 FROM $table WHERE id = ?1', id);
    Future<int?> kept(String table, int? id, RestoreConflict lost) async {
      if (id == null) return null;
      if (await has(table, id)) return id;
      conflicts.add(lost);
      return null;
    }

    if (!await has('accounts', was.accountId)) {
      return const RestoreOutcome(
        restored: false,
        conflicts: {RestoreConflict.accountGone},
      );
    }
    // A copy read in since: it stays, and this one is not put back beside
    // it (screen 4). The deletion is kept as history.
    if (await _copySince(deleted) != null) {
      await (_db.update(_db.deletedTransactions)
            ..where((d) => d.transactionId.equals(was.id)))
          .write(DeletedTransactionsCompanion(restoredAt: Value(_clock())));
      await forgetTombstone(_db, was.id);
      return const RestoreOutcome(
        restored: true,
        conflicts: {RestoreConflict.copyKept},
      );
    }
    // Kept as history: when it came back (S4).
    await (_db.update(_db.deletedTransactions)
          ..where((d) => d.transactionId.equals(was.id)))
        .write(DeletedTransactionsCompanion(restoredAt: Value(_clock())));
    // Marked not a transaction, its message's balance was kept with no
    // transaction: back as a transaction, its own columns hold it again.
    if (was.messageHash case final hash?) {
      await (_db.delete(_db.balanceObservations)..where(
            (o) =>
                o.kind.equals('enquiry') &
                o.messageHash.equals(hash) &
                o.transactionId.isNull(),
          ))
          .go();
    }

    if (deleted.loan case final loan? when !await has('lent_loans', loan.id)) {
      await _db.into(_db.lentLoans).insert(loan);
    }
    if (deleted.debt case final debt? when !await has('debts', debt.id)) {
      await _db.into(_db.debts).insert(debt);
      for (final i in deleted.debtInstalments) {
        await _db.into(_db.debtInstalments).insertOnConflictUpdate(i);
      }
    }
    // Each comes back unlinked; its link to the transaction that carried
    // it is put back below, once that transaction names the loan again.
    for (final p in deleted.loanPayments) {
      if (!await has('lent_loans', p.lentLoanId) &&
          !await has('debts', p.debtId)) {
        continue;
      }
      await _db
          .into(_db.loanPayments)
          .insertOnConflictUpdate(p.copyWith(transactionId: const Value(null)));
    }
    if (deleted.loan case final loan?) {
      for (final MapEntry(key: other, value: category)
          in deleted.paidLoan.entries) {
        await (_db.update(
          _db.transactions,
        )..where((t) => t.id.equals(other) & t.lentLoanId.isNull())).write(
          TransactionsCompanion(
            lentLoanId: Value(loan.id),
            categoryOverrideId: Value(category),
          ),
        );
      }
    }
    if (deleted.debt case final debt?) {
      await (_db.update(_db.transactions)
            ..where((t) => t.id.isIn(deleted.paidDebt) & t.debtId.isNull()))
          .write(TransactionsCompanion(debtId: Value(debt.id)));
    }
    for (final p in deleted.loanPayments) {
      if (p.transactionId case final linked?) {
        await relinkHandRepayment(_db, p.id, linked);
      }
    }

    // Its own transfer comes back when the other side is still free.
    final partner = was.transferPairId == null
        ? null
        : await _row(was.transferPairId!);
    final pairs = partner != null && partner.transferPairId == null;
    final keptToo =
        was.transferPairId != null &&
        partner == null &&
        await _kept(was.transferPairId!) != null;
    if (was.transferPairId != null && !pairs && !keptToo) {
      conflicts.add(RestoreConflict.transferTaken);
    }
    await _db
        .into(_db.transactions)
        .insert(
          was.copyWith(
            payeeId: Value(
              await kept('payees', was.payeeId, RestoreConflict.payeeGone),
            ),
            categoryOverrideId: Value(
              await kept(
                'categories',
                was.categoryOverrideId,
                RestoreConflict.categoryGone,
              ),
            ),
            autoCategoryId: Value(
              await has('categories', was.autoCategoryId)
                  ? was.autoCategoryId
                  : null,
            ),
            goalId: Value(
              await kept('goals', was.goalId, RestoreConflict.linkGone),
            ),
            debtId: Value(
              await kept('debts', was.debtId, RestoreConflict.linkGone),
            ),
            lentLoanId: Value(
              await kept(
                'lent_loans',
                was.lentLoanId,
                RestoreConflict.linkGone,
              ),
            ),
            transferAccountId: Value(
              await has('accounts', was.transferAccountId)
                  ? was.transferAccountId
                  : null,
            ),
            transferPairId: Value(pairs ? partner.id : null),
          ),
        );
    if (pairs) {
      await (_db.update(_db.transactions)
            ..where((t) => t.id.equals(partner.id)))
          .write(TransactionsCompanion(transferPairId: Value(was.id)));
    }
    await forgetTombstone(_db, was.id);
    // A correction put back is part of its trail (audit B7).
    if (was.kind == TransactionKind.correction) {
      await keepInTrail(
        _db,
        row: was,
        action: TrailAction.restored,
        at: _clock(),
      );
    }
    for (final tag in deleted.tagIds) {
      if (!await has('tags', tag)) {
        conflicts.add(RestoreConflict.tagGone);
        continue;
      }
      await _db
          .into(_db.transactionTags)
          .insertOnConflictUpdate(
            TransactionTagsCompanion.insert(transactionId: was.id, tagId: tag),
          );
    }
    if (deleted.etims) {
      await _db
          .into(_db.etimsCosts)
          .insertOnConflictUpdate(
            EtimsCostsCompanion.insert(transactionId: Value(was.id)),
          );
    }
    for (final part in deleted.parts) {
      await _db
          .into(_db.transactionParts)
          .insertOnConflictUpdate(
            part.copyWith(
              categoryId: Value(
                await kept(
                  'categories',
                  part.categoryId,
                  RestoreConflict.categoryGone,
                ),
              ),
            ),
          );
    }
    for (final a in deleted.taxAllocations) {
      if (!await has('tax_obligations', a.obligationId)) {
        conflicts.add(RestoreConflict.taxGone);
        continue;
      }
      await _db.into(_db.taxPaymentAllocations).insertOnConflictUpdate(a);
    }
    for (final a in deleted.billAllocations) {
      final there = a.recurringId != null
          ? await has('recurring', a.recurringId)
          : await has('budget_items', a.budgetItemId);
      if (!there) {
        conflicts.add(RestoreConflict.billGone);
        continue;
      }
      await _db.into(_db.billAllocations).insertOnConflictUpdate(a);
    }
    for (final a in deleted.leakage) {
      await _db.into(_db.leakageAssessments).insertOnConflictUpdate(a);
    }
    await linkSavingsPayments(_db, [was.id]);
    await syncSaccos(_db, transactionIds: [was.id]);
    await writeQuietSide(_db, was.id);
    // The other side deleted with it comes back with it, paired.
    if (keptToo) {
      final side = await restoreWithConflicts(
        (await _kept(was.transferPairId!))!,
      );
      conflicts.addAll(side.conflicts);
    }
    return RestoreOutcome(restored: true, conflicts: conflicts);
  });
}

final transactionEditsProvider = Provider<TransactionEdits>(
  (ref) => TransactionEdits(
    ref.watch(appDatabaseProvider),
    ref.watch(transactionsRepositoryProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Ends a delete run only to read what it would change (rolled back).
class _WhatIf implements Exception {
  const _WhatIf();
}
