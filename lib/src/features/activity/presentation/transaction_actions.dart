import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/lending/loan_link.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../../lending/application/lending_providers.dart';
import '../application/transaction_edit.dart';
import 'correct_row_sheet.dart';
import 'delete_impact_sheet.dart';
import 'edit_history_screen.dart';

/// What the transaction sheet says about changing a transaction itself
/// (decision 0036).
abstract final class TransactionEditText {
  static const edit = 'Edit';
  static const delete = 'Delete';

  /// In the sheet's top line, for one typed in by hand.
  static const addedByHand = 'Added by hand';

  static String deleteTitle(String name) => 'Delete $name?';

  /// "500 from Cash on 19 Nov. It leaves your totals and Cash's balance."
  static String deleteBody({
    required String money,
    required String account,
    required bool outflow,
    required String day,
    String? loan,
  }) => [
    '$money ${outflow ? 'from' : 'into'} $account on $day.',
    "It leaves your totals and $account's balance.",
    ?loan,
    'You can bring it back from Deleted transactions for 30 days.',
  ].join(' ');

  /// What deleting does to the loan it is linked to.
  static String loanGoes(LoanLink link, String person, String money) =>
      switch (link) {
        LoanLink.lent => 'The loan to $person goes with it.',
        LoanLink.borrowed => 'The loan from $person goes with it.',
        LoanLink.repaidLent => 'What $person owes you goes back up by $money.',
        LoanLink.repaidBorrowed =>
          'Outstanding debt to $person goes back up by $money.',
      };

  static String deleted(String name) => 'Deleted $name.';
  static const saved = 'Saved.';
  static const undoEdit = 'Undo last edit';
  static const editUndone = 'Last edit undone.';
  static const undo = 'Undo';
  static const notBack = 'It could not come back: its account is gone.';

  /// Under the amount of one a message or a statement says.
  static String fromSource(String account, {required bool statement}) {
    final what = statement ? 'statement' : 'message';
    return "From $account's $what, so its amount and date stay as the "
        '$what says.';
  }

  static const hide = 'Hide from totals';
  static const countAgain = 'Count in totals again';

  /// Under the amount of one hidden from totals.
  static String hiddenNote(String account, {required bool statement}) =>
      "Hidden from totals. It still counts in $account's balance, as the "
      '${statement ? 'statement' : 'message'} says.';

  static String hidden(String name) => '$name is hidden from totals.';
  static String countedAgain(String name) => '$name counts in totals again.';

  /// Under the amount of a business's sale or record.
  static const throughItsRecord =
      'It changes through its sale or record, not here.';
}

/// How long the notes after Delete, hiding and counting again offer Undo
/// (decision 0036).
const undoNoteDuration = Duration(seconds: 10);

/// Under a transaction's amount on its sheet: what can be done to the
/// transaction itself (decision 0036). One typed in by hand has Edit and
/// Delete; one a message or a statement says keeps its amount and date,
/// says so, and can be hidden from totals; a business's sale or record
/// changes through it. Nothing
/// for the rest, whose sheet has its own way back (Undo this correction,
/// switching back, the savings account's page).
class TransactionActions extends ConsumerWidget {
  const TransactionActions({
    required this.id,
    required this.name,
    required this.accountName,
    required this.amountMinor,
    required this.currency,
    required this.occurredAt,
    required this.outflow,
    required this.onEdit,
    this.accountId,
    super.key,
  });

  final int id;

  /// Its account, for correcting a row read from a message (screen 5).
  final int? accountId;

  /// What the sheet calls it: its payee, or the name typed.
  final String name;
  final String accountName;
  final int amountMinor;
  final String currency;
  final DateTime occurredAt;
  final bool outflow;

  /// Opens the edit form.
  final VoidCallback onEdit;

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final money = shownMoney(context, amountMinor, currency: currency);
    final loan = ref.read(loanLinksProvider).value?[id];
    // A linked one says first what changes on each side, or is refused
    // (Phase 1, screen 3; D-13); a plain one keeps the one-line confirm.
    final impact = await ref.read(deleteImpactProvider(id).future);
    if (!context.mounted) return;
    final linked = impact != null && impact.linked;
    final loanText = loan == null
        ? null
        : TransactionEditText.loanGoes(loan.link, loan.person, money);
    final choice = linked
        ? await confirmLinkedDelete(
            context,
            impact: impact,
            thing: (
              name: name,
              accountName: accountName,
              amountMinor: amountMinor,
              currency: currency,
              outflow: outflow,
            ),
            loan: loanText,
          )
        : await confirmDelete(
            context,
            title: TransactionEditText.deleteTitle(name),
            body: TransactionEditText.deleteBody(
              money: money,
              account: accountName,
              outflow: outflow,
              day: shortDate(CalendarDate.local(occurredAt)),
              loan: loanText,
            ),
          )
        ? LinkedDelete.all
        : LinkedDelete.none;
    if (choice == LinkedDelete.none || !context.mounted) return;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final undo = await ref
        .read(transactionEditorProvider)
        .delete(
          id,
          // Both sides of an own move unless the person chose this one
          // only (HX-41).
          otherSide:
              linked && impact.otherSide != null && choice == LinkedDelete.all,
        );
    // The sheet closes with it, so the note goes to the screen below.
    navigator.pop();
    if (undo == null) return;
    showNoteOn(
      messenger,
      TransactionEditText.deleted(name),
      action: TransactionEditText.undo,
      actionFor: undoNoteDuration,
      onAction: () => unawaited(
        undo().then((back) {
          if (back || !navigator.mounted) return;
          showNote(
            navigator.context,
            TransactionEditText.notBack,
            problem: true,
          );
        }),
      ),
    );
  }

  /// Hides it from totals, or counts it again, with a note to undo it.
  Future<void> _setHidden(
    BuildContext context,
    WidgetRef ref, {
    required bool hidden,
  }) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final editor = ref.read(transactionEditorProvider);
    await editor.setHidden(id, hidden: hidden);
    // The sheet closes, so the note shows on the screen below with the row.
    navigator.pop();
    showNoteOn(
      messenger,
      hidden
          ? TransactionEditText.hidden(name)
          : TransactionEditText.countedAgain(name),
      action: TransactionEditText.undo,
      actionFor: undoNoteDuration,
      onAction: () => unawaited(editor.setHidden(id, hidden: !hidden)),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final changes = ref.watch(rowOriginProvider(id)).value;
    final origin = changes?.origin;
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall!.copyWith(
      color: PesaColors.of(context).textMuted,
    );
    Widget says(String text) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(text, key: const Key('transaction-source-note'), style: note),
    );
    return switch (origin) {
      RowOrigin.byHand => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _handButtons(context, ref),
            // Phase 1, S4: the earlier values are kept; the latest edit
            // can be undone here, as the note after Save sits under the
            // sheet.
            if (changes!.hasHistory) _history(context, ref, changes),
          ],
        ),
      ),
      RowOrigin.message || RowOrigin.statement => _read(
        context,
        ref,
        changes!,
        says,
        statement: origin == RowOrigin.statement,
      ),
      RowOrigin.business => says(TransactionEditText.throughItsRecord),
      _ => const SizedBox.shrink(),
    };
  }

  /// Hide from totals (or Count in totals again) and Correct, side by
  /// side, for one a message or a statement says.
  List<Widget> _readButtons(
    BuildContext context,
    WidgetRef ref,
    RowChanges changes, {
    required bool statement,
  }) => [
    if (changes.hidden)
      OutlinedButton.icon(
        key: const Key('transaction-unhide'),
        icon: const Icon(Icons.visibility_outlined),
        label: const Text(TransactionEditText.countAgain),
        onPressed: () => _setHidden(context, ref, hidden: false),
      )
    else if (changes.canHide)
      OutlinedButton.icon(
        key: const Key('transaction-hide'),
        icon: const Icon(Icons.visibility_off_outlined),
        label: const Text(TransactionEditText.hide),
        onPressed: () => _setHidden(context, ref, hidden: true),
      ),
    // Phase 1, screen 5 (D-11): its type and category can be corrected;
    // the message's facts stay.
    if (accountId case final account?)
      OutlinedButton.icon(
        key: const Key('transaction-correct'),
        icon: const Icon(Icons.edit_note_outlined),
        label: const Text(CorrectRowText.open),
        onPressed: () async {
          final navigator = Navigator.of(context);
          final messenger = ScaffoldMessenger.of(context);
          final undo = await showCorrectRowSheet(
            context,
            id: id,
            accountId: account,
            statement: statement,
          );
          if (undo == null) return;
          // Marked not a transaction: the row is gone, so its sheet closes
          // and the note goes to the screen below.
          navigator.pop();
          showNoteOn(
            messenger,
            CorrectRowText.marked,
            action: TransactionEditText.undo,
            actionFor: undoNoteDuration,
            onAction: () => unawaited(undo()),
          );
        },
      ),
  ];

  /// Undo last edit: the earlier values are kept (Phase 1, S4), and the
  /// note after Save sits under the open sheet. Beside it, Edit history,
  /// undone edits too (Phase 2, L-10).
  Widget _history(BuildContext context, WidgetRef ref, RowChanges changes) =>
      Wrap(
        children: [
          if (changes.edited)
            TextButton.icon(
              key: const Key('transaction-undo-edit'),
              icon: const Icon(Icons.undo),
              label: const Text(TransactionEditText.undoEdit),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                if (await ref.read(transactionEditorProvider).undoEdit(id)) {
                  showNoteOn(messenger, TransactionEditText.editUndone);
                }
              },
            ),
          TextButton.icon(
            key: const Key('transaction-edit-history'),
            icon: const Icon(Icons.history),
            label: const Text(EditHistoryText.open),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => EditHistoryScreen(id: id),
              ),
            ),
          ),
        ],
      );

  /// Edit and Delete, side by side, for one typed in by hand.
  Widget _handButtons(BuildContext context, WidgetRef ref) => Row(
    children: [
      Expanded(
        child: OutlinedButton.icon(
          key: const Key('transaction-edit'),
          icon: const Icon(Icons.edit_outlined),
          label: const Text(TransactionEditText.edit),
          onPressed: onEdit,
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: OutlinedButton.icon(
          key: const Key('transaction-delete'),
          icon: const Icon(Icons.delete_outline),
          label: const Text(TransactionEditText.delete),
          onPressed: () => _delete(context, ref),
        ),
      ),
    ],
  );

  /// One a message or a statement says: why its amount and date stay, and
  /// Hide from totals, or Count in totals again once hidden.
  Widget _read(
    BuildContext context,
    WidgetRef ref,
    RowChanges changes,
    Widget Function(String) says, {
    required bool statement,
  }) {
    final hidden = changes.hidden;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        says(
          hidden
              ? TransactionEditText.hiddenNote(
                  accountName,
                  statement: statement,
                )
              : TransactionEditText.fromSource(
                  accountName,
                  statement: statement,
                ),
        ),
        if (_readButtons(context, ref, changes, statement: statement)
            case final buttons when buttons.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(
              children: [
                for (final (i, b) in buttons.indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(child: b),
                ],
              ],
            ),
          ),
        if (changes.hasHistory) _history(context, ref, changes),
      ],
    );
  }
}
