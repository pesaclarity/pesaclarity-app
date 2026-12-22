import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/clock.dart';
import '../../../domain/debts/debt.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/states.dart';
import '../application/debt_actions.dart';
import 'debt_sheet.dart' show refreshDebts;
import 'interest_split.dart';

/// Opens "Repayment" for [debt]: a payment made by hand, such as cash, that
/// no message brought in.
Future<void> showDebtPaymentSheet(
  BuildContext context, {
  required Debt debt,
  required CalendarDate today,
}) => showAppSheet<void>(
  context: context,
  builder: (_) => DebtPaymentSheet(debt: debt, today: today),
);

/// A repayment on [debt], its day and, for a loan with interest, how much
/// of it was interest.
class DebtPaymentSheet extends ConsumerStatefulWidget {
  const DebtPaymentSheet({required this.debt, required this.today, super.key});

  final Debt debt;
  final CalendarDate today;

  @override
  ConsumerState<DebtPaymentSheet> createState() => _DebtPaymentSheetState();
}

class _DebtPaymentSheetState extends ConsumerState<DebtPaymentSheet> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: _suggested());
  final _interest = TextEditingController();
  late CalendarDate _on = widget.today;
  var _busy = false;

  /// What the lender expects each time, no more than is owed.
  String _suggested() {
    final d = widget.debt;
    final expected = d.minimumPaymentMinor < d.balanceMinor
        ? d.minimumPaymentMinor
        : d.balanceMinor;
    return expected <= 0
        ? ''
        : formatMoney(
            Money(expected, currency: d.currency),
            withCurrency: false,
          );
  }

  @override
  void dispose() {
    _amount.dispose();
    _interest.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final amount = AmountField.amountFrom(_amount.text)!;
    final interest = AmountField.amountFrom(_interest.text);
    final debt = widget.debt;
    setState(() => _busy = true);
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final shown = shownMoney(context, amount, currency: debt.currency);
    // Today keeps the time it was typed; another day is that day.
    final now = container.read(clockProvider)();
    final at = _on == CalendarDate.local(now) ? now : _on.startInstant;
    await container
        .read(debtActionsProvider)
        .recordPayment(
          debt.id,
          at,
          amount,
          // Empty or 0 keeps it all principal.
          interestMinor: interest == null || interest == 0 ? null : interest,
        );
    refreshDebts(container);
    if (mounted) Navigator.of(context).pop();
    showNoteOn(messenger, 'Paid $shown to ${debt.lender}');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final debt = widget.debt;
    final payment = AmountField.amountFrom(_amount.text) ?? 0;
    final interest = AmountField.amountFrom(_interest.text) ?? 0;
    return Form(
      key: _form,
      child: SheetBody(
        title: 'Repayment',
        subtitle: debt.lender,
        children: [
          AmountField(
            key: const Key('debt-pay-amount'),
            controller: _amount,
            label: 'Amount',
            currency: debt.currency,
            requireAmount: true,
            autofocus: true,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          if (debt.chargesInterest) ...[
            AmountField(
              key: const Key('debt-pay-interest'),
              controller: _interest,
              label: InterestText.interestInIt,
              allowZero: true,
              onChanged: (_) => setState(() {}),
              validator: (i) => interestError(i, payment),
            ),
            const SizedBox(height: 4),
            Text(InterestText.interestHint, style: theme.textTheme.bodySmall),
            if (payment > 0 && interest > 0 && interest <= payment) ...[
              const SizedBox(height: 12),
              InterestSplit(paymentMinor: payment, interestMinor: interest),
            ],
            const SizedBox(height: 12),
          ],
          DateField(
            label: 'Paid on',
            value: _on,
            firstDate: widget.today.addDays(-365),
            lastDate: widget.today,
            onChanged: (date) => setState(() => _on = date ?? widget.today),
          ),
          const SizedBox(height: 8),
          // A message's payment counts by itself, so only what one missed.
          Text(
            'Payments in your messages count on their own.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('debt-pay-save'),
            onPressed: _busy ? null : _save,
            child: const Text('Record repayment'),
          ),
        ],
      ),
    );
  }
}
