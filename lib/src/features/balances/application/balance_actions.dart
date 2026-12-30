import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/balances_repository.dart';
import '../../../data/repositories/categories_repository.dart';
import '../../../data/repositories/fuliza_tracking.dart';
import '../../../data/repositories/ledger_controls_repository.dart';
import '../../../data/repositories/transaction_edits.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/enums.dart';
import '../../../domain/ledger/balance_check.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/ledger/own_move_question.dart';
import '../data/missing_entries.dart';

/// The balances, for setting, correcting and adding to them.
final balanceEditsProvider = Provider<BalancesRepository>(
  (ref) => ref.watch(balancesRepositoryProvider),
);

/// Whether the open space shows Fuliza; false while that loads.
final fulizaShownProvider = Provider<bool>(
  (ref) => ref.watch(fulizaTrackingProvider).value?.shown ?? false,
);

/// Whether the open space has Fuliza and the person tracks it; unseen
/// while that loads.
final fulizaTrackingNowProvider = Provider<FulizaTracking>(
  (ref) => ref.watch(fulizaTrackingProvider).value ?? FulizaTracking.unseen,
);

/// Sets the open space's "Track Fuliza" switch to [track].
Future<void> setFulizaTracked(WidgetRef ref, bool track) =>
    ref.read(fulizaTrackedProvider.notifier).setTracked(track);

/// Takes back a fix just made.
typedef FixUndo = Future<void> Function();

/// Applies [fix]. Returns how to take it back exactly, read now so Undo
/// still works once the sheet has closed; null when it changed nothing.
/// A copy comes back through Recently deleted; a moved payment moves back.
Future<FixUndo?> applyGapFix(WidgetRef ref, GapFix fix) async {
  final repository = ref.read(balancesRepositoryProvider);
  switch (fix) {
    case RemoveCopy(:final entryId, :final keptId):
      final removed = await repository.removeCopy(entryId, keptId: keptId);
      if (removed == null) return null;
      return () => repository.putBackCopy(removed);
    case MoveHere(:final entryId, :final toAccountId):
      final was = await repository.moveToAccount(entryId, toAccountId);
      if (was == null) return null;
      return () => repository.moveToAccount(entryId, was);
  }
}

/// Records a correction that closes [gap], just before its later balance.
/// Returns how to take it back: the correction goes to Recently deleted
/// and the trail keeps it, as any undone correction.
Future<FixUndo> correctGap(
  WidgetRef ref,
  BalanceGap gap,
  String currency,
) async {
  final repository = ref.read(balancesRepositoryProvider);
  final id = await recordGapCorrection(repository, gap, currency);
  return () => repository.undoCorrection(id);
}

/// [correctGap] in [repository]. Two balances printed in the same minute
/// leave no time between them: the correction then goes with the later one
/// and states its balance, so the balances that follow count from it.
/// Returns the correction's id.
Future<int> recordGapCorrection(
  BalancesRepository repository,
  BalanceGap gap,
  String currency,
) {
  final at = gap.to.occurredAt.subtract(const Duration(seconds: 1));
  if (!identical(gap.from, gap.to) &&
      !gap.to.occurredAt.isAfter(gap.from.occurredAt)) {
    return repository.setBalance(
      gap.accountId,
      statedMinor: gap.reportedMinor,
      differenceMinor: gap.gapMinor,
      at: gap.to.occurredAt,
      currency: currency,
      checkpointId: gap.to.isEnquiry ? null : gap.to.id,
    );
  }
  return repository.addGapCorrection(
    gap.accountId,
    differenceMinor: gap.gapMinor,
    at: at.isAfter(gap.from.occurredAt) || identical(gap.from, gap.to)
        ? at
        : gap.from.occurredAt,
    currency: currency,
    checkpointId: gap.to.isEnquiry ? null : gap.to.id,
  );
}

/// Adds a payment missing from [gap] on account [accountId], in the
/// category with [categoryKey] when there is one, linked to the gap's item.
Future<void> addMissingEntry(
  WidgetRef ref, {
  required BalanceGap gap,
  required int accountId,
  required DateTime at,
  required int amountMinor,
  required bool out,
  required TransactionKind kind,
  required String currency,
  required String? counterpartyName,
  required String? categoryKey,
}) async {
  final categoryId = categoryKey == null
      ? null
      : (await ref.read(categoriesRepositoryProvider).byKey(categoryKey))?.id;
  final id = await ref
      .read(transactionsRepositoryProvider)
      .add(
        missingEntry(
          accountId: accountId,
          at: at,
          amountMinor: amountMinor,
          out: out,
          kind: kind,
          currency: currency,
          counterpartyName: counterpartyName,
          categoryId: categoryId,
        ),
      );
  await _linkToGap(ref, gap, currency, id);
}

/// Links [id], added for [gap], to the gap's item (audit B8).
Future<void> _linkToGap(
  WidgetRef ref,
  BalanceGap gap,
  String currency,
  int id,
) => ref
    .read(ledgerControlsRepositoryProvider)
    .linkAdded(
      gap,
      currency: currency,
      transactionId: id,
      at: ref.read(clockProvider)(),
    );

/// Answers "Was this a move between your accounts?" for [question].
Future<void> answerOwnMove(
  WidgetRef ref,
  OwnMoveQuestion question, {
  required bool yes,
}) => ref
    .read(transactionsRepositoryProvider)
    .answerOwnMove(question.outflowId, question.inflowId, yes: yes);

/// Takes [shown] out of its own transfer: unpairs it, or forgets the other
/// account it waits for.
Future<void> unmatchOwnTransfer(WidgetRef ref, LedgerEntry shown) {
  final transactions = ref.read(transactionsRepositoryProvider);
  return shown.transferPairId != null
      ? transactions.unmatch(shown.id)
      : transactions.setTransferAccount(shown.id, null);
}

/// Pairs money out [outflowId] with money in [inflowId] as an own transfer.
Future<void> matchOwnTransfer(WidgetRef ref, int outflowId, int inflowId) =>
    ref.read(transactionsRepositoryProvider).match(outflowId, inflowId);

/// Marks transaction [id] as money moved to or from account [accountId],
/// whose side can come later.
Future<void> setTransferAccount(WidgetRef ref, int id, int accountId) =>
    ref.read(transactionsRepositoryProvider).setTransferAccount(id, accountId);

/// Removes balance correction [id].
Future<void> undoCorrection(WidgetRef ref, int id) =>
    ref.read(balancesRepositoryProvider).undoCorrection(id);

/// Deletes transaction [id] with [reason] kept beside it in Recently
/// deleted (never a silent removal; it can be put back for 30 days).
Future<void> deleteWithReason(WidgetRef ref, int id, String reason) =>
    ref.read(transactionEditsProvider).delete(id, reason: reason);

/// Adds this side of a move between own accounts whose other side,
/// [other], is on another account: the same amount the other way on
/// [accountId] at [at], paired with it. Returns the new entry's id, for
/// [undoAdding].
Future<int> addOwnMoveSide(
  WidgetRef ref, {
  required int accountId,
  required LedgerEntry other,
  required DateTime at,
  required String? otherName,
}) async {
  final transactions = ref.read(transactionsRepositoryProvider);
  final out = other.isInflow;
  final id = await transactions.add(
    missingEntry(
      accountId: accountId,
      at: at,
      amountMinor: other.amountMinor,
      out: out,
      kind: out ? TransactionKind.sent : TransactionKind.received,
      currency: other.currency,
      counterpartyName: otherName,
      categoryId: null,
    ),
  );
  await transactions.match(out ? id : other.id, out ? other.id : id);
  return id;
}

/// Adds cash taken out of [accountId] at [at] as a move into
/// [cashAccountId], never as spending, the side on [accountId] linked to
/// [gap]'s item. Returns both new entries' ids, for [undoAdding].
Future<List<int>> addCashWithdrawal(
  WidgetRef ref, {
  required BalanceGap gap,
  required int accountId,
  required int cashAccountId,
  required DateTime at,
  required int amountMinor,
  required String currency,
  required String? accountName,
}) async {
  final transactions = ref.read(transactionsRepositoryProvider);
  final out = await transactions.add(
    missingEntry(
      accountId: accountId,
      at: at,
      amountMinor: amountMinor,
      out: true,
      kind: TransactionKind.withdrawal,
      currency: currency,
      counterpartyName: 'Cash',
      categoryId: null,
    ),
  );
  final into = await transactions.add(
    missingEntry(
      accountId: cashAccountId,
      at: at,
      amountMinor: amountMinor,
      out: false,
      kind: TransactionKind.withdrawal,
      currency: currency,
      counterpartyName: accountName,
      categoryId: null,
    ),
  );
  await transactions.match(out, into);
  await _linkToGap(ref, gap, currency, out);
  return [out, into];
}

/// How to take back entries just added by a fix: each goes to Recently
/// deleted with the reason, and the other side of an own move is left as
/// it was. Read now, so Undo still works once the sheet has closed.
Future<void> Function(List<int> ids) undoAdding(WidgetRef ref) {
  final edits = ref.read(transactionEditsProvider);
  return (ids) async {
    for (final id in ids) {
      await edits.delete(id, reason: 'Undone in the balance check');
    }
  };
}
