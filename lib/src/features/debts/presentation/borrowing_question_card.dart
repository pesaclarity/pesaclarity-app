import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/debts/debt.dart';
import '../../../domain/enums.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/borrowing_actions.dart';
import 'debt_sheet.dart' show debtTypeLabel;

/// What "Is this one of your debts?" says (Phase 1, NW-1; mockup 7).
abstract final class BorrowingText {
  static const title = 'Is this one of your debts?';
  static String line(String amount, String? from, String day) =>
      from == null ? '$amount in · $day' : '$amount in from $from · $day';
  static String left(String amount) => '$amount still counted';
  static String itsThe(String lender) => 'It’s the $lender';
  static const itsOneOf = 'It’s one of my debts';
  static const newDebt = 'A new debt';
  static const notBorrowed = 'Not borrowed';
  static const notBorrowedDone = 'Not counted as borrowed';
  static const linkedDone = 'Linked to the debt';
  static const addedDone = 'Debt added';
  static const whichDebt = 'Which debt?';
  static const kind = 'Kind of debt';
  static const lender = 'Lender';
  static const lenderMissing = 'Enter a name, such as KCB or a relative.';
  static const save = 'Save';
}

/// One piece of borrowed money no debt holds, and the three answers. It
/// counts beside the debts until answered; nothing is matched by amount.
class BorrowingQuestionCard extends StatelessWidget {
  const BorrowingQuestionCard({
    required this.entry,
    required this.leftMinor,
    required this.debts,
    super.key,
  });

  final LedgerEntry entry;
  final int leftMinor;

  /// The debts in [entry]'s currency it can be.
  final List<Debt> debts;

  String? get _from {
    final name = (entry.counterpartyName ?? entry.payeeName)?.trim();
    return name == null || name.isEmpty ? null : name;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final day = CalendarDate.local(entry.occurredAt);
    final amount = shownMoney(context, entry.amountMinor, withCurrency: true);
    final messenger = ScaffoldMessenger.of(context);
    final container = ProviderScope.containerOf(context, listen: false);
    final id = entry.id;
    return Card(
      key: Key('borrowing-$id'),
      child: Padding(
        padding: const EdgeInsets.all(Layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(BorrowingText.title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 2),
            Text(
              [
                BorrowingText.line(amount, _from, dayLabel(day)),
                if (leftMinor != entry.amountMinor)
                  BorrowingText.left(
                    shownMoney(context, leftMinor, withCurrency: false),
                  ),
              ].join(' · '),
              style: theme.textTheme.bodySmall!.copyWith(
                color: colors.textMuted,
              ),
            ),
            const SizedBox(height: 8),
            if (debts.length == 1)
              _Answer(
                key: Key('borrowing-$id-debt'),
                label: BorrowingText.itsThe(debts.single.lender),
                onPressed: () async {
                  await borrowingIsDebt(container, id, debts.single.id);
                  _note(messenger, BorrowingText.linkedDone);
                },
              )
            else if (debts.length > 1)
              _Answer(
                key: Key('borrowing-$id-debt'),
                label: BorrowingText.itsOneOf,
                onPressed: () => showAppSheet<void>(
                  context: context,
                  builder: (_) =>
                      _WhichDebtSheet(transactionId: id, debts: debts),
                ),
              ),
            _Answer(
              key: Key('borrowing-$id-new'),
              label: BorrowingText.newDebt,
              onPressed: () => showAppSheet<void>(
                context: context,
                builder: (_) =>
                    _NewDebtSheet(transactionId: id, lender: _from ?? ''),
              ),
            ),
            _Answer(
              key: Key('borrowing-$id-no'),
              label: BorrowingText.notBorrowed,
              onPressed: () async {
                await borrowingNotBorrowed(container, id);
                messenger
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: const Text(BorrowingText.notBorrowedDone),
                      action: SnackBarAction(
                        label: 'Undo',
                        onPressed: () => borrowingAskAgain(container, id),
                      ),
                      persist: false,
                    ),
                  );
              },
            ),
          ],
        ),
      ),
    );
  }
}

void _note(ScaffoldMessengerState messenger, String words) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(words)));

class _Answer extends StatelessWidget {
  const _Answer({required this.label, required this.onPressed, super.key});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: SizedBox(
      width: double.infinity,
      child: OutlinedButton(onPressed: onPressed, child: Text(label)),
    ),
  );
}

class _WhichDebtSheet extends StatelessWidget {
  const _WhichDebtSheet({required this.transactionId, required this.debts});

  final int transactionId;
  final List<Debt> debts;

  @override
  Widget build(BuildContext context) => SheetBody(
    title: BorrowingText.whichDebt,
    children: [
      for (final d in debts)
        ListTile(
          key: Key('borrowing-which-${d.id}'),
          title: Text(d.lender),
          subtitle: Text(debtTypeLabel(d.type)),
          trailing: Text(shownMoney(context, d.balanceMinor)),
          onTap: () async {
            final messenger = ScaffoldMessenger.of(context);
            final navigator = Navigator.of(context);
            await borrowingIsDebt(
              ProviderScope.containerOf(context, listen: false),
              transactionId,
              d.id,
            );
            navigator.pop();
            _note(messenger, BorrowingText.linkedDone);
          },
        ),
    ],
  );
}

class _NewDebtSheet extends StatefulWidget {
  const _NewDebtSheet({required this.transactionId, required this.lender});

  final int transactionId;
  final String lender;

  @override
  State<_NewDebtSheet> createState() => _NewDebtSheetState();
}

class _NewDebtSheetState extends State<_NewDebtSheet> {
  final _form = GlobalKey<FormState>();
  late final _lender = TextEditingController(
    text: widget.lender.length > 80
        ? widget.lender.substring(0, 80)
        : widget.lender,
  );
  var _type = DebtType.mobileLoan;
  var _busy = false;

  @override
  void dispose() {
    _lender.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    await borrowingIsNewDebt(
      ProviderScope.containerOf(context, listen: false),
      widget.transactionId,
      lender: _lender.text.trim(),
      type: _type,
    );
    navigator.pop();
    _note(messenger, BorrowingText.addedDone);
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: SheetBody(
      title: BorrowingText.newDebt,
      children: [
        ChoiceMenu<DebtType>(
          key: const Key('borrowing-new-type'),
          name: BorrowingText.kind,
          expand: true,
          options: [
            // A SACCO loan is added with its SACCO; Fuliza and overdrafts
            // with their accounts.
            for (final type in DebtType.values)
              if (type != DebtType.saccoLoan &&
                  type != DebtType.fuliza &&
                  type != DebtType.overdraft)
                (type, debtTypeLabel(type)),
          ],
          value: _type,
          onChanged: (type) => setState(() => _type = type),
        ),
        const SizedBox(height: 12),
        LabeledField(
          label: BorrowingText.lender,
          child: TextFormField(
            key: const Key('borrowing-new-lender'),
            controller: _lender,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [LengthLimitingTextInputFormatter(80)],
            validator: (text) => (text ?? '').trim().isEmpty
                ? BorrowingText.lenderMissing
                : null,
          ),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('borrowing-new-save'),
          onPressed: _busy ? null : _save,
          child: const Text(BorrowingText.save),
        ),
      ],
    ),
  );
}
