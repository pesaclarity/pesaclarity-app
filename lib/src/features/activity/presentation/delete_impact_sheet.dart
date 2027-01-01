import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routing/app_routes.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../application/transaction_edit.dart';

/// What the delete sheet for a linked transaction says (Phase 1, screen 3;
/// mockup approved as D-14).
abstract final class DeleteImpactText {
  static const ownMove = 'Delete this own move?';
  static const repayment = 'Delete this repayment?';
  static String plain(String name) => 'Delete $name?';
  static const refused = 'Can’t delete this';

  static const deleteBoth = 'Delete both';
  static const deleteThisOnly = 'Delete this side only';
  static String otherStays(String account) =>
      'Only this side goes. The side on $account stays on its own and '
      'counts as money in or out. $kept';
  static const delete = 'Delete';
  static const cancel = 'Cancel';
  static const close = 'Close';

  /// "+5,000 back" on an account money left; "−5,000 off" on one it came
  /// into.
  static String back(String money) => '+$money back';
  static String off(String money) => '−$money off';
  static String owedLabel(String lender) => '$lender owed';
  static String owed(String before, String after) => '$before → $after';
  static const taxPaid = 'Tax paid by it';
  static const taxNoLonger = 'No longer paid';
  static String bills(int n) => n == 1 ? 'Bill paid by it' : '$n bills';
  static const billsNoLonger = 'Comes off';

  static const kept = 'Kept in Deleted transactions for 30 days.';
  static const bothNote =
      'Both sides go together. This removes the record only; the real '
      'transfer is not undone. $kept';
  static const owedNote =
      'Outstanding debt goes back up. The real payment is not undone. $kept';
  static const plainNote = 'This removes the record only. $kept';

  static String held(DeleteHold hold) => switch (hold.by) {
    HeldBy.invoicePayment =>
      'It pays invoice ${hold.label}'
          '${hold.party == null ? '' : ' for ${hold.party}'}.',
    HeldBy.clientReceipt => 'It is a receipt from ${hold.party}.',
    HeldBy.clientCredit => 'It is a credit for ${hold.party}.',
    HeldBy.reimbursableExpense =>
      "It pays ${hold.label} for a client's expense"
          '${hold.party == null ? '' : ' (${hold.party})'}.',
  };

  static String heldNote(HeldBy by) => switch (by) {
    HeldBy.invoicePayment =>
      'Remove the payment from the invoice first, then delete it here. '
          'Nothing is changed.',
    HeldBy.clientReceipt =>
      "Remove the receipt from the client's page first, then delete it "
          'here. Nothing is changed.',
    HeldBy.clientCredit =>
      'Reverse the credit first, then delete it here. Nothing is changed.',
    HeldBy.reimbursableExpense =>
      'Unlink it from the expense first, then delete it here. The expense '
          'is kept.',
  };

  static const unlink = 'Unlink from the expense';
  static const unlinked = 'Unlinked. Delete it again to remove it.';

  static String open(String label) => 'Open $label';
}

/// The transaction a delete sheet is about, as its sheet shows it.
typedef DeletedThing = ({
  String name,
  String accountName,
  int amountMinor,
  String currency,
  bool outflow,
});

/// What the person chose on the delete sheet for a linked transaction.
enum LinkedDelete {
  /// Cancelled, closed, or refused (D-13): nothing goes.
  none,

  /// It goes, and with an own move both sides go together: the default
  /// (HX-41), so the side left behind never counts as spending.
  all,

  /// Only this side of an own move goes; the other stays, unpaired.
  thisSideOnly,
}

/// Opens the sheet for deleting a linked transaction and returns what the
/// person chose ([LinkedDelete.none] on Cancel, or when it is refused).
Future<LinkedDelete> confirmLinkedDelete(
  BuildContext context, {
  required DeleteImpact impact,
  required DeletedThing thing,
  String? loan,
}) async =>
    await showAppSheet<LinkedDelete>(
      context: context,
      builder: (_) =>
          DeleteImpactSheet(impact: impact, thing: thing, loan: loan),
    ) ??
    LinkedDelete.none;

class DeleteImpactSheet extends ConsumerWidget {
  const DeleteImpactSheet({
    required this.impact,
    required this.thing,
    this.loan,
    super.key,
  });

  final DeleteImpact impact;
  final DeletedThing thing;

  /// What it does to the loan it is linked to, said as the plain confirm
  /// says it, so the linked sheet leaves nothing out (L-3).
  final String? loan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final note = theme.textTheme.bodySmall!.copyWith(
      color: PesaColors.of(context).textMuted,
    );
    String money(int minor, String currency) =>
        shownMoney(context, minor, currency: currency);
    final navigator = Navigator.of(context);
    if (impact.hold case final hold?) {
      final invoice = hold.by == HeldBy.invoicePayment;
      return SheetBody(
        title: DeleteImpactText.refused,
        children: [
          Text(DeleteImpactText.held(hold), key: const Key('delete-held')),
          const SizedBox(height: 8),
          Text(DeleteImpactText.heldNote(hold.by), style: note),
          const SizedBox(height: 16),
          if (invoice)
            FilledButton(
              key: const Key('delete-held-open'),
              onPressed: () {
                final router = GoRouter.of(context);
                navigator.pop(LinkedDelete.none);
                router.push(AppRoutes.consultingInvoice(hold.recordId));
              },
              child: Text(DeleteImpactText.open(hold.label ?? '')),
            ),
          if (invoice) const SizedBox(height: 8),
          if (hold.by == HeldBy.reimbursableExpense) ...[
            FilledButton(
              key: const Key('delete-held-unlink'),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                await ref
                    .read(transactionEditorProvider)
                    .unlinkExpense(hold.recordId);
                navigator.pop(LinkedDelete.none);
                showNoteOn(messenger, DeleteImpactText.unlinked);
              },
              child: const Text(DeleteImpactText.unlink),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton(
            onPressed: () => navigator.pop(LinkedDelete.none),
            child: const Text(DeleteImpactText.close),
          ),
        ],
      );
    }
    final side = impact.otherSide;
    final owed = impact.owed;
    String effect(bool outflow, int minor, String currency) => outflow
        ? DeleteImpactText.back(money(minor, currency))
        : DeleteImpactText.off(money(minor, currency));
    Widget row(String label, String value, {Key? key}) => Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(value, style: theme.textTheme.bodyLarge),
        ],
      ),
    );
    return SheetBody(
      title: side != null
          ? DeleteImpactText.ownMove
          : owed != null
          ? DeleteImpactText.repayment
          : DeleteImpactText.plain(thing.name),
      children: [
        row(
          thing.accountName,
          effect(thing.outflow, thing.amountMinor, thing.currency),
          key: const Key('delete-impact-this'),
        ),
        if (side != null)
          row(
            side.accountName,
            effect(side.outflow, side.amountMinor, side.currency),
            key: const Key('delete-impact-other'),
          ),
        if (owed != null)
          row(
            DeleteImpactText.owedLabel(owed.lender),
            DeleteImpactText.owed(
              money(owed.beforeMinor, owed.currency),
              money(owed.afterMinor, owed.currency),
            ),
            key: const Key('delete-impact-owed'),
          ),
        if (impact.taxPaid)
          row(DeleteImpactText.taxPaid, DeleteImpactText.taxNoLonger),
        if (impact.billsPlaced > 0)
          row(
            DeleteImpactText.bills(impact.billsPlaced),
            DeleteImpactText.billsNoLonger,
          ),
        if (loan case final loan? when owed == null) ...[
          const SizedBox(height: 8),
          Text(loan, key: const Key('delete-impact-loan')),
        ],
        const SizedBox(height: 8),
        Text(
          side != null
              ? DeleteImpactText.bothNote
              : owed != null
              ? DeleteImpactText.owedNote
              : DeleteImpactText.plainNote,
          style: note,
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('delete-impact-go'),
          style: FilledButton.styleFrom(
            backgroundColor: theme.colorScheme.error,
            foregroundColor: theme.colorScheme.onError,
          ),
          onPressed: () => navigator.pop(LinkedDelete.all),
          child: Text(
            side != null
                ? DeleteImpactText.deleteBoth
                : DeleteImpactText.delete,
          ),
        ),
        if (side != null) ...[
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('delete-impact-this-only'),
            onPressed: () => navigator.pop(LinkedDelete.thisSideOnly),
            child: const Text(DeleteImpactText.deleteThisOnly),
          ),
          const SizedBox(height: 4),
          Text(
            DeleteImpactText.otherStays(side.accountName),
            key: const Key('delete-impact-this-only-note'),
            style: note,
          ),
        ],
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => navigator.pop(LinkedDelete.none),
          child: const Text(DeleteImpactText.cancel),
        ),
      ],
    );
  }
}
