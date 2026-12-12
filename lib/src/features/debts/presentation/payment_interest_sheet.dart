import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/debts/debt.dart';
import '../../../domain/debts/next_due.dart';
import '../../../domain/time/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../theme/pesa_colors.dart';
import '../application/debt_actions.dart';
import 'debt_sheet.dart' show refreshDebts;
import 'debts_screen.dart' show debtRateLabel;
import 'interest_split.dart';

/// Opens the sheet to say how much of [debt]'s last payment was interest.
Future<void> showPaymentInterestSheet(
  BuildContext context, {
  required Debt debt,
  required DebtPayment payment,
  required RepaymentRef ref,
  required int thisYear,
}) => showAppSheet<void>(
  context: context,
  builder: (context) => PaymentInterestSheet(
    debt: debt,
    payment: payment,
    paymentRef: ref,
    thisYear: thisYear,
  ),
);

/// Interest in this payment: one amount, no more than the payment, filled
/// in with a suggestion the person checks against the statement.
class PaymentInterestSheet extends StatefulWidget {
  const PaymentInterestSheet({
    required this.debt,
    required this.payment,
    required this.paymentRef,
    required this.thisYear,
    super.key,
  });

  final Debt debt;
  final DebtPayment payment;
  final RepaymentRef paymentRef;
  final int thisYear;

  @override
  State<PaymentInterestSheet> createState() => _PaymentInterestSheetState();
}

class _PaymentInterestSheetState extends State<PaymentInterestSheet> {
  final _form = GlobalKey<FormState>();
  late final int _suggested = widget.debt.suggestedMonthlyInterest().clamp(
    0,
    widget.payment.amountMinor,
  );
  late final _interest = TextEditingController(
    text: AmountField.textOf(widget.paymentRef.interestMinor ?? _suggested),
  );
  var _busy = false;

  @override
  void dispose() {
    _interest.dispose();
    super.dispose();
  }

  /// Saves what the field holds, or clears it with [clear]. Empty or 0 is
  /// all principal again.
  Future<void> _save({bool clear = false}) async {
    if (!clear && !_form.currentState!.validate()) return;
    final typed = AmountField.amountFrom(_interest.text) ?? 0;
    final interestMinor = clear || typed == 0 ? null : typed;
    setState(() => _busy = true);
    final container = ProviderScope.containerOf(context, listen: false);
    await container
        .read(debtActionsProvider)
        .setPaymentInterest(widget.paymentRef, interestMinor);
    refreshDebts(container);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall!.copyWith(
      color: PesaColors.of(context).textMuted,
    );
    final payment = widget.payment.amountMinor;
    final interest = AmountField.amountFrom(_interest.text) ?? 0;
    final debt = widget.debt;
    return Form(
      key: _form,
      child: SheetBody(
        title: InterestText.sheetTitle,
        subtitle: [
          debt.lender,
          dayLabel(widget.payment.date, thisYear: widget.thisYear),
          shownMoney(context, payment, withCurrency: true),
        ].join(' · '),
        children: [
          AmountField(
            key: const Key('payment-interest'),
            controller: _interest,
            label: InterestText.interest,
            allowZero: true,
            autofocus: true,
            onChanged: (_) => setState(() {}),
            validator: (value) => interestError(value, payment),
          ),
          if (_suggested > 0) ...[
            const SizedBox(height: 4),
            Text(
              InterestText.suggested(
                amount: shownMoney(context, _suggested, withCurrency: true),
                rate: debtRateLabel(debt.annualRateBasisPoints),
                owed: shownMoney(
                  context,
                  debt.balanceMinor,
                  withCurrency: true,
                ),
              ),
              style: muted,
            ),
          ],
          if (interest <= payment) ...[
            const SizedBox(height: 12),
            InterestSplit(paymentMinor: payment, interestMinor: interest),
          ],
          const SizedBox(height: 20),
          FilledButton(
            key: const Key('payment-interest-save'),
            onPressed: _busy ? null : _save,
            child: const Text('Save'),
          ),
          if (widget.paymentRef.interestMinor != null) ...[
            const SizedBox(height: 8),
            TextButton(
              key: const Key('payment-interest-clear'),
              onPressed: _busy ? null : () => _save(clear: true),
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
              ),
              child: const Text(InterestText.clear),
            ),
          ],
        ],
      ),
    );
  }
}
