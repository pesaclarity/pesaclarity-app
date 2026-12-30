import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/app_database.dart';
import '../../../data/repositories/consulting_billing_repository.dart';
import '../../../data/repositories/transaction_edits.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/ledger/delete_impact.dart';
import '../../../domain/ledger/edit_history.dart';
import '../../../domain/ledger/row_correction.dart';
import '../../../domain/ledger/row_origin.dart';
import '../../../domain/ledger/transaction_changes.dart';
import '../../../domain/sharing/share_rules.dart';
import '../../categoriser/application/auto_categoriser.dart';
import '../../categoriser/application/categoriser_providers.dart';
import '../../sharing/application/share_providers.dart';
import 'activity_providers.dart';

export '../../../domain/ledger/delete_impact.dart';
export '../../../domain/ledger/restore_outcome.dart';
export '../../../domain/ledger/row_correction.dart';
export '../../../domain/ledger/row_origin.dart';
export '../../../domain/ledger/transaction_changes.dart';

/// Whether, in a shared space, [row] is another member's and the space's
/// "Someone else's transactions" rule keeps it from this member: a viewer
/// changes nothing; anyone may change what they added or typed in; the
/// Owner, and a chama's Treasurer, may change anything; others may unless
/// the rule says only the Owner.
bool keptFromMe(
  TransactionRecord row,
  ShareOverview share,
  SharePolicy policy,
) {
  if (!share.shared) return false;
  final role = share.myRole;
  if (!role.canSend) return true;
  final by = row.addedBy;
  if (by == null || by == share.myId || row.recordedBy == share.myId) {
    return false;
  }
  return policy.level(RuleArea.others) == ChangeLevel.restricted &&
      !policy.trusted(role);
}

/// What transaction [id] is for editing, deleting and hiding (see
/// [rowOrigin] and [canHideFromTotals]); null once it is gone. Follows
/// every change to the ledger and to the space's members and rule.
final rowOriginProvider = FutureProvider.autoDispose.family<RowChanges?, int>((
  ref,
  id,
) async {
  ref.watch(ledgerChangesProvider);
  final found = await ref.watch(transactionEditsProvider).factsOf(id);
  if (found == null) return null;
  final (row, facts, role) = found;
  final share = await ref.watch(shareOverviewProvider.future);
  final policy = await ref.watch(sharePolicyProvider.future);
  final origin = rowOrigin(
    facts.withKeptToOthers(keptFromMe(row, share, policy)),
  );
  final edits = ref.read(transactionEditsProvider);
  return RowChanges(
    origin,
    hidden: row.hiddenFromTotals,
    edited:
        (origin == RowOrigin.byHand ||
            origin == RowOrigin.message ||
            origin == RowOrigin.statement) &&
        (await edits.historyOf(id)).isNotEmpty,
    // Undone edits too: the history keeps them (L-10).
    hasHistory: (await edits.editHistory(id))?.$2.isNotEmpty ?? false,
    canHide: canHideFromTotals(
      origin,
      role,
      // transactions.goal_id is retiring (D8, DB-43): no goal reads it,
      // so it links the row to nothing.
      linked: row.lentLoanId != null || row.debtId != null,
    ),
  );
});

/// A transaction's edit history, as its screen shows it (Phase 2, L-10):
/// its edits newest first with what each changed, how it was added, and
/// the names its accounts and categories show by.
class EditHistoryView {
  const EditHistoryView({
    required this.now,
    required this.added,
    required this.source,
    required this.steps,
    required this.accountNames,
    required this.categoryNames,
  });

  final EditSnapshot now;

  /// Its values as first kept: before its first edit, else as now.
  final EditSnapshot added;
  final TransactionSource source;
  final List<EditStep> steps;
  final Map<int, String> accountNames;
  final Map<int, String> categoryNames;
}

/// [EditHistoryView] of transaction [id]; null once it is gone. Follows
/// every change to the ledger.
final editHistoryProvider = FutureProvider.autoDispose
    .family<EditHistoryView?, int>((ref, id) async {
      ref.watch(ledgerChangesProvider);
      final found = await ref.watch(transactionEditsProvider).editHistory(id);
      if (found == null) return null;
      final (row, versions) = found;
      final accounts = await ref.watch(activityAccountsProvider.future);
      final categories = await ref.watch(activityCategoriesProvider.future);
      final now = editSnapshotOf(row);
      final first = [...versions]..sort((a, b) => a.id.compareTo(b.id));
      return EditHistoryView(
        now: now,
        added: first.firstOrNull?.before ?? now,
        source: row.source,
        steps: editSteps(versions, now),
        accountNames: {for (final a in accounts.values) a.id: a.name},
        categoryNames: {for (final c in categories.values) c.id: c.name},
      );
    });

/// What a row read from a message or a statement said, as first read
/// (Phase 1, screen 5): shown, kept as it was, beside a correction.
typedef AsRead = ({
  bool outflow,
  int amountMinor,
  String currency,
  String? name,
  String? receiptNo,
  int? categoryId,
  int? transferAccountId,
  bool outflowNow,
});

final asReadProvider = FutureProvider.autoDispose.family<AsRead?, int>((
  ref,
  id,
) async {
  ref.watch(ledgerChangesProvider);
  final edits = ref.watch(transactionEditsProvider);
  final first = await edits.asRead(id);
  final now = (await edits.factsOf(id))?.$1;
  if (first == null || now == null) return null;
  return (
    outflow: first.direction == TransactionDirection.outflow,
    amountMinor: first.amountMinor,
    currency: first.currency,
    name: first.counterpartyName,
    receiptNo: first.receiptNo,
    categoryId: now.categoryOverrideId,
    transferAccountId: now.transferAccountId,
    outflowNow: now.direction == TransactionDirection.outflow,
  );
});

/// What deleting transaction [id] changes beyond its own account, or the
/// record that holds it (Phase 1, screen 3; D-13). Read when Delete is
/// tapped.
final deleteImpactProvider = FutureProvider.autoDispose
    .family<DeleteImpact?, int>(
      (ref, id) => ref.watch(transactionEditsProvider).impactOf(id),
    );

/// Edit, Delete and bringing a deleted transaction back, for the
/// transaction sheet.
class TransactionEditor {
  TransactionEditor(this._ref);

  final Ref _ref;

  TransactionEdits get _edits => _ref.read(transactionEditsProvider);

  /// Takes its supplier payment off reimbursable expense [expenseId], so
  /// that payment can then be deleted (D-16).
  Future<void> unlinkExpense(int expenseId) => _ref
      .read(consultingBillingRepositoryProvider)
      .unlinkExpensePayment(expenseId);

  /// Saves [changes] over [id]. A new name gets its category predicted
  /// again, unless the person chose one.
  Future<void> edit(int id, TransactionChanges changes) async {
    if (!await _edits.edit(id, changes)) return;
    if (changes.categoryId != null) return;
    final suggester = _ref.read(categorySuggesterProvider);
    if (suggester == null) return;
    unawaited(
      _ref
          .read(autoCategoriserProvider)
          .autoCategorise(suggester, transactionIds: [id]),
    );
  }

  /// Puts back every one of [ids] (screen 4): each as [restoreDeleted]
  /// would, the two sides of an own move together.
  Future<Map<int, RestoreOutcome>> restoreAll(Iterable<int> ids) =>
      _edits.restoreAll(ids);

  /// Corrects what row [id], read from a message or a statement, really
  /// is (Phase 1, screen 5; D-11).
  Future<bool> correct(int id, RowCorrection correction) =>
      _edits.correct(id, correction);

  /// Undoes [id]'s latest edit (Phase 1, S4). Returns false when there is
  /// nothing to undo.
  Future<bool> undoEdit(int id) => _edits.undoEdit(id);

  /// Hides [id] from totals, or counts it again.
  Future<void> setHidden(int id, {required bool hidden}) =>
      _edits.setHidden(id, hidden: hidden);

  /// Puts back [id] from Recently deleted, with the same id, tags and
  /// links. Returns false when it cannot: its account is gone.
  Future<bool> restoreDeleted(int id) => _edits.restoreDeleted(id);

  /// "Not a transaction" on row [id], read from a message or a statement
  /// (D-11): it waits in Recently deleted and its message's balance is kept
  /// as evidence. Returns what brings it back, or null when it was gone.
  /// Throws [DeleteRefused] when an invoice payment or a client's receipt
  /// or credit holds it (D-13).
  Future<Future<bool> Function()?> notATransaction(int id) async {
    final edits = _edits;
    final deleted = await edits.notATransaction(id);
    if (deleted == null) return null;
    return () => edits.restore(deleted);
  }

  /// "Same payment" on a card payment in another currency and its
  /// account's debit when no rate was kept for their day (Phase 2, L-9):
  /// see [TransactionEdits.sameCardPayment]. Returns what brings both back
  /// as they were, or null when nothing changed.
  Future<Future<bool> Function()?> sameCardPayment(
    int cardId,
    int debitId,
  ) async {
    final edits = _edits;
    final deleted = await edits.sameCardPayment(cardId, debitId);
    if (deleted == null) return null;
    return () async {
      final back = await edits.restore(deleted);
      return await edits.undoEdit(cardId) && back;
    };
  }

  /// "Restore earlier value" on [step] of [id]'s history (Phase 2, L-10):
  /// what it changed goes back, as a new edit. Returns false when nothing
  /// changed.
  Future<bool> restoreEarlier(int id, EditStep step) => step.canRestore
      ? _edits.restoreEarlier(id, step.versionId, step.fields.toSet())
      : Future.value(false);

  /// Lets go of [ids] in Recently deleted, for good.
  Future<void> forget(Iterable<int> ids) => _edits.forget(ids);

  /// Deletes [id]. Returns what brings it back as it was (true when it
  /// did), or null when it was gone already.
  ///
  /// [reason], when given, is kept with it; with [otherSide], the other
  /// side of its own transfer goes too (see [TransactionEdits.delete]).
  Future<Future<bool> Function()?> delete(
    int id, {
    String? reason,
    bool otherSide = false,
  }) async {
    final edits = _edits;
    final deleted = await edits.delete(
      id,
      reason: reason,
      otherSide: otherSide,
    );
    if (deleted == null) return null;
    return () => edits.restore(deleted);
  }
}

/// A transaction Recently deleted keeps (decision 0036), as its list
/// shows it.
class DeletedRow {
  const DeletedRow({
    required this.id,
    required this.accountId,
    required this.occurredAt,
    required this.amountMinor,
    required this.currency,
    required this.outflow,
    required this.goesAt,
    this.name,
    this.reason,
    this.otherSide,
    this.conflicts = const {},
  });

  final int id;
  final int accountId;

  /// The other side of an own move deleted with it: the two come back
  /// together and show as one row (screen 4).
  final DeletedRow? otherSide;

  /// What would not come back as it was, flagged before anything is put
  /// back (screen 4).
  final Set<RestoreConflict> conflicts;

  /// Every id it stands for: itself and the other side.
  List<int> get ids => [id, ?otherSide?.id];

  /// Whole days left before it goes for good, counted from [today].
  int daysLeft(DateTime today) {
    final left = DateTime.utc(
      goesAt.year,
      goesAt.month,
      goesAt.day,
    ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
    return left < 0 ? 0 : left;
  }

  final DateTime occurredAt;
  final int amountMinor;
  final String currency;
  final bool outflow;

  /// When it goes for good.
  final DateTime goesAt;

  /// Who it was paid to or received from, as typed.
  final String? name;

  /// Why it was deleted, when a reason was given.
  final String? reason;
}

/// What Recently deleted keeps in the open space, newest deletion first.
/// What is older than 30 days goes when it is first read.
final recentlyDeletedProvider = StreamProvider.autoDispose<List<DeletedRow>>((
  ref,
) async* {
  final edits = ref.watch(transactionEditsProvider);
  await edits.forgetOld();
  yield* edits.watchDeleted().asyncMap((kept) async {
    DeletedRow rowOf(KeptDeletion k, Set<RestoreConflict> conflicts) =>
        DeletedRow(
          id: k.deleted.row.id,
          accountId: k.deleted.row.accountId,
          occurredAt: k.deleted.row.occurredAt,
          amountMinor: k.deleted.row.amountMinor,
          currency: k.deleted.row.currency,
          outflow: k.deleted.row.direction == TransactionDirection.outflow,
          goesAt: k.goesAt,
          name: k.deleted.row.counterpartyName,
          reason: k.deleted.reason,
          conflicts: conflicts,
        );
    final byId = {for (final k in kept) k.deleted.row.id: k};
    final shown = <int>{};
    final rows = <DeletedRow>[];
    for (final k in kept) {
      final id = k.deleted.row.id;
      if (!shown.add(id)) continue;
      final pair = k.deleted.row.transferPairId;
      final other = pair == null ? null : byId[pair];
      final conflicts = await edits.conflictsOf(k.deleted);
      if (other != null && shown.add(pair!)) {
        // Both sides deleted together: one row, the money-out side first.
        final out = k.deleted.row.direction == TransactionDirection.outflow;
        final (first, second) = out ? (k, other) : (other, k);
        final otherConflicts = await edits.conflictsOf(other.deleted);
        // Each side's partner is waiting here, so a taken pair is not one.
        Set<RestoreConflict> real(Set<RestoreConflict> c) =>
            c.difference({RestoreConflict.transferTaken});
        final firstConflicts = real(out ? conflicts : otherConflicts);
        final secondConflicts = real(out ? otherConflicts : conflicts);
        rows.add(
          DeletedRow(
            id: first.deleted.row.id,
            accountId: first.deleted.row.accountId,
            occurredAt: first.deleted.row.occurredAt,
            amountMinor: first.deleted.row.amountMinor,
            currency: first.deleted.row.currency,
            outflow:
                first.deleted.row.direction == TransactionDirection.outflow,
            goesAt: first.goesAt,
            name: first.deleted.row.counterpartyName,
            reason: first.deleted.reason,
            otherSide: rowOf(second, secondConflicts),
            conflicts: {...firstConflicts, ...secondConflicts},
          ),
        );
      } else {
        rows.add(rowOf(k, conflicts));
      }
    }
    return rows;
  });
});

final transactionEditorProvider = Provider<TransactionEditor>(
  TransactionEditor.new,
);
