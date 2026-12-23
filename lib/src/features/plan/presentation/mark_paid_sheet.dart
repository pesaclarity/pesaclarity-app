import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/plan/month_plan.dart';
import '../../../domain/plan/plan_payment.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../../debts/presentation/debts_screen.dart' show monthLabel;
import '../../documents/presentation/proof_file_field.dart';
import '../application/plan_payment_actions.dart';
import '../application/plan_providers.dart';

/// What mockup 17 says.
abstract final class MarkPaidText {
  static const markPaid = 'Mark paid';
  static String title(String name) => 'Mark ${name.toLowerCase()} paid';
  static const amount = 'Amount paid';
  static const datePaid = 'Date paid';
  static const paidFrom = 'Paid from';
  static const outside = 'An account not in the app';
  static const outsideHint = "e.g. a partner's or work account";
  static const payee = 'Payee';
  static const fromPlan = 'from plan';
  static const reference = 'Reference / code (optional)';
  static const proofSection = 'Proof (optional)';
  static const proof = 'Pasted message';
  static const proofHint =
      'Pasting a confirmation message fills amount, date and code for you '
      'to check.';
  static const note = 'Note (optional)';
  static const whatTitle = 'Effect';
  static const what =
      'Counts this bill as paid in your plan, once. Balances change only '
      'when the message or statement line arrives: we then match it to '
      'this instead of counting it twice. Undo keeps a record of what was '
      'marked.';
  static String save(String money) => 'Mark paid · $money';
  static String done(String day, {required bool proof}) =>
      'Paid $day · marked by you${proof ? ' · proof attached' : ''}';
  static const attachProof = 'Attach proof';
  static const undo = 'Undo';
  static const waiting = 'Manual, waiting for a message';
  static const matched = 'Matched to a message';
  static const finalLabel = 'Confirmed as final';
  static const duplicate =
      'A message for this came anyway: it counts, this mark does not.';
  static const samePayment = 'A payment like this came. Same payment?';
  static const yesSame = 'Yes, same';
  static const notSame = 'No';
  static const matchNow = 'Match now';
  static const confirmFinal = 'Confirm as final';
  static const noMatch = 'No matching message or statement line yet.';
  static const already = 'Already marked paid for this due date.';
}

/// Opens "Mark … paid" for recurring [line], due [line.dueDate].
Future<void> showMarkPaidSheet(BuildContext context, PlanLine line) =>
    showAppSheet<void>(
      context: context,
      builder: (context) => MarkPaidSheet(line: line),
    );

class MarkPaidSheet extends ConsumerStatefulWidget {
  const MarkPaidSheet({required this.line, super.key});

  final PlanLine line;

  @override
  ConsumerState<MarkPaidSheet> createState() => _MarkPaidSheetState();
}

class _MarkPaidSheetState extends ConsumerState<MarkPaidSheet> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: AmountField.textOf(widget.line.amountMinor),
  );
  final _reference = TextEditingController();
  final _proof = TextEditingController();
  final _note = TextEditingController();
  late CalendarDate _paidOn = widget.line.dueDate!;
  ProofFile? _file;

  /// Null is "an account not in the app".
  int? _accountId;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _reference.dispose();
    _proof.dispose();
    _note.dispose();
    super.dispose();
  }

  void _readPasted(String text) {
    final read = PastedConfirmation.read(text);
    setState(() {
      if (read.amountMinor != null) {
        _amount.text = AmountField.textOf(read.amountMinor!);
      }
      if (read.date != null) _paidOn = read.date!;
      if (read.reference != null) _reference.text = read.reference!;
    });
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    try {
      await ref
          .read(planPaymentActionsProvider)
          .markPaid(
            recurringId: widget.line.sourceId!,
            dueOn: widget.line.dueDate!,
            amountMinor: AmountField.amountFrom(_amount.text)!,
            paidOn: _paidOn,
            accountId: _accountId,
            reference: _reference.text,
            proofText: _proof.text,
            proofFile: _file,
            note: _note.text,
          );
      navigator.pop();
    } on StateError {
      if (mounted) showNote(context, MarkPaidText.already, problem: true);
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final accounts = ref.watch(markPaidAccountsProvider).value ?? const [];
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final amount = AmountField.amountFrom(_amount.text) ?? 0;
    return Form(
      key: _form,
      child: SheetBody(
        title: MarkPaidText.title(widget.line.name),
        children: [
          AmountField(
            key: const Key('mark-paid-amount'),
            controller: _amount,
            label: MarkPaidText.amount,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          DateField(
            key: const Key('mark-paid-date'),
            label: MarkPaidText.datePaid,
            value: _paidOn,
            firstDate: CalendarDate(2000, 1, 1),
            lastDate: today,
            onChanged: (d) {
              if (d != null) setState(() => _paidOn = d);
            },
          ),
          const SizedBox(height: 16),
          Text(
            MarkPaidText.paidFrom,
            style: TextStyle(color: colors.textMuted),
          ),
          RadioGroup<int?>(
            groupValue: _accountId,
            onChanged: (v) => setState(() => _accountId = v),
            child: Column(
              children: [
                for (final a in accounts)
                  RadioListTile<int?>(
                    key: Key('mark-paid-account-${a.id}'),
                    contentPadding: EdgeInsets.zero,
                    value: a.id,
                    title: Text(a.name),
                  ),
                const RadioListTile<int?>(
                  key: Key('mark-paid-outside'),
                  contentPadding: EdgeInsets.zero,
                  value: null,
                  title: Text(MarkPaidText.outside),
                  subtitle: Text(MarkPaidText.outsideHint),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          LabeledField(
            label: MarkPaidText.payee,
            child: Text(
              '${widget.line.billName ?? widget.line.name} · '
              '${MarkPaidText.fromPlan}',
            ),
          ),
          const SizedBox(height: 16),
          LabeledField(
            label: MarkPaidText.reference,
            child: TextFormField(
              key: const Key('mark-paid-reference'),
              controller: _reference,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            MarkPaidText.proofSection.toUpperCase(),
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 8),
          LabeledField(
            label: MarkPaidText.proof,
            child: TextFormField(
              key: const Key('mark-paid-proof'),
              controller: _proof,
              minLines: 2,
              maxLines: 5,
              onChanged: _readPasted,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            MarkPaidText.proofHint,
            style: TextStyle(color: colors.textMuted),
          ),
          const SizedBox(height: 12),
          ProofFileField(
            key: const Key('mark-paid-file'),
            file: _file,
            onChanged: (f) => setState(() => _file = f),
          ),
          const SizedBox(height: 16),
          LabeledField(
            label: MarkPaidText.note,
            child: TextFormField(
              key: const Key('mark-paid-note'),
              controller: _note,
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    MarkPaidText.whatTitle,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  const Text(MarkPaidText.what),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('mark-paid-save'),
            onPressed: _saving ? null : _save,
            child: Text(MarkPaidText.save(shownMoney(context, amount))),
          ),
        ],
      ),
    );
  }
}

/// Whether [line] is a recurring bill that can be marked paid without a
/// transaction (mockup 17): an outgoing one in an open month.
bool canMarkPaid(PlanView view, PlanLine line) =>
    !view.isClosed &&
    line.source == PlanLineSource.recurring &&
    line.sourceId != null &&
    line.dueDate != null &&
    !view.plan.isIncome(line);

/// [MarkedPaidRow] for [line] in [view], or null when it cannot be marked.
/// [line] may come from an earlier copy of [view], as from the calendar, so
/// it is matched by its bill and due date too.
Widget? markPaidRowFor(
  PlanView view,
  PlanLine line, {
  EdgeInsetsGeometry padding = MarkedPaidRow.listPadding,
}) {
  if (!canMarkPaid(view, line)) return null;
  bool same(PlanLine l) =>
      identical(l, line) ||
      (l.source == line.source &&
          l.sourceId == line.sourceId &&
          l.dueDate == line.dueDate);
  final payment = view.markedPaid
      .where(
        (p) =>
            p.recurringId == line.sourceId &&
            CalendarDate.local(p.dueOn) == line.dueDate,
      )
      .firstOrNull;
  final lines = [for (final c in view.review.categories) ...c.lines];
  final progress =
      lines.where((l) => identical(l.line, line)).firstOrNull ??
      lines.where((l) => same(l.line)).firstOrNull;
  return MarkedPaidRow(
    line: progress?.line ?? line,
    payment: payment,
    duplicateOf: payment == null ? null : view.possibleDuplicates[payment.id],
    guess: payment == null ? null : view.openGuesses[payment.id],
    isPaid: progress?.isPaid ?? false,
    padding: padding,
  );
}

/// Under a bill on Plan: "Mark paid", or what was marked with Undo, its
/// state, and Match now / Confirm as final while it waits (mockup 17 A, C).
/// While a guessed duplicate's question is open, only Yes and No show.
class MarkedPaidRow extends ConsumerWidget {
  const MarkedPaidRow({
    required this.line,
    required this.payment,
    required this.duplicateOf,
    required this.isPaid,
    this.guess,
    this.padding = listPadding,
    super.key,
  });

  /// Inset as a line of Plan's list.
  static const listPadding = EdgeInsets.fromLTRB(16, 0, 16, 12);

  final PlanLine line;
  final MarkedPayment? payment;

  /// Around it: [listPadding] in a list, less in a sheet.
  final EdgeInsetsGeometry padding;
  final int? duplicateOf;

  /// A transaction guessed as this payment, whose question is open
  /// (DB-20).
  final int? guess;

  /// Whether a transaction already paid it, so there is nothing to mark.
  final bool isPaid;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = payment;
    final colors = PesaColors.of(context);
    final repo = ref.read(planPaymentActionsProvider);
    if (p == null) {
      if (isPaid) return const SizedBox.shrink();
      return Padding(
        padding: padding,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton(
            key: Key('mark-paid-${line.sourceId}-${line.dueDate}'),
            onPressed: () => showMarkPaidSheet(context, line),
            child: const Text(MarkPaidText.markPaid),
          ),
        ),
      );
    }
    final status = PlanPaymentStatus.of(p.status);
    final paidOn = CalendarDate.local(p.paidOn);
    final day =
        '${paidOn.day} ${monthLabel(paidOn.yearMonth).split(' ').first}';
    return Padding(
      key: Key('marked-paid-${p.id}'),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            MarkPaidText.done(day, proof: p.proofDocumentId != null),
            style: TextStyle(color: colors.textMuted),
          ),
          const SizedBox(height: 6),
          Tag(
            switch (status) {
              PlanPaymentStatus.waiting => MarkPaidText.waiting,
              PlanPaymentStatus.matched => MarkPaidText.matched,
              PlanPaymentStatus.final_ => MarkPaidText.finalLabel,
            },
            tone: status == PlanPaymentStatus.waiting
                ? Tone.warning
                : Tone.success,
          ),
          if (guess != null) ...[
            const SizedBox(height: 6),
            const Text(MarkPaidText.samePayment),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: Key('same-payment-yes-${p.id}'),
                  onPressed: () => repo.sameAsGuess(p.id),
                  child: const Text(MarkPaidText.yesSame),
                ),
                OutlinedButton(
                  key: Key('same-payment-no-${p.id}'),
                  onPressed: () => repo.notSamePayment(p.id),
                  child: const Text(MarkPaidText.notSame),
                ),
              ],
            ),
          ] else if (duplicateOf != null) ...[
            const SizedBox(height: 6),
            const Text(MarkPaidText.duplicate),
          ],
          // Owner decision (23 Dec 2026, DB-20): while "Same payment?" is
          // open, only its answers show; Match now would do what Yes does.
          if (guess == null) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (status == PlanPaymentStatus.waiting) ...[
                  OutlinedButton(
                    key: Key('match-now-${p.id}'),
                    onPressed: () async {
                      final found = await repo.matchNow(p.id);
                      if (!found && context.mounted) {
                        showNote(context, MarkPaidText.noMatch);
                      }
                    },
                    child: const Text(MarkPaidText.matchNow),
                  ),
                  OutlinedButton(
                    key: Key('confirm-final-${p.id}'),
                    onPressed: () async {
                      await repo.confirmFinal(p.id);
                    },
                    child: const Text(MarkPaidText.confirmFinal),
                  ),
                ],
                if (p.proofDocumentId != null) ...[
                  OutlinedButton(
                    key: Key('marked-proof-view-${p.id}'),
                    onPressed: () async {
                      final f = await repo.proof(p.id);
                      if (f != null && context.mounted) {
                        await showProofViewer(context, f);
                      }
                    },
                    child: const Text(ProofText.view),
                  ),
                  TextButton(
                    key: Key('marked-proof-remove-${p.id}'),
                    onPressed: () async {
                      if (await confirmRemoveProof(context)) {
                        await repo.removeProof(p.id);
                      }
                    },
                    child: const Text(ProofText.remove),
                  ),
                ] else
                  OutlinedButton(
                    key: Key('marked-proof-attach-${p.id}'),
                    onPressed: () async {
                      final f = await pickProof(context, ref, photo: false);
                      if (f != null) await repo.attachProof(p.id, f);
                    },
                    child: const Text(MarkPaidText.attachProof),
                  ),
                TextButton(
                  key: Key('marked-undo-${p.id}'),
                  onPressed: () async {
                    await repo.undo(p.id);
                  },
                  child: const Text(MarkPaidText.undo),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
