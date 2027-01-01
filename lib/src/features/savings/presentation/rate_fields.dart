import 'package:material_ui/material_ui.dart';

import '../../../core/money/rate_text.dart';
import '../../../domain/enums.dart';
import '../../../domain/savings/account_rate.dart';
import '../../../domain/savings/interest_estimate.dart';
import '../../../domain/savings/rate_history.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/figure_box.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';

/// Words for rates on savings.
abstract final class RateText {
  static const currentYield = 'Current yield a year (optional)';
  static String yieldHint(String? setOn) =>
      "Changes daily. Update it from the fund's latest rate"
      '${setOn == null ? '.' : '; last set $setOn.'}';
  static const monthBeforeTax = 'Estimated this month, before tax';
  static String withholding(int basisPoints) =>
      'Withholding tax ${ratePercent(basisPoints)} (estimate)';
  static const monthNet = 'Estimated this month, net';
  static const bank = 'Bank';
  static const bankHint = 'Such as KCB';
  static const amount = 'Amount deposited';
  static const fixedRate = 'Interest a year (fixed)';
  static const start = 'Start';
  static const term = 'Term';
  static const interestPaid = 'Interest paid';
  static const atMaturity = 'At maturity';
  static const monthly = 'Monthly';
  static const matures = 'Matures';
  static const interestBeforeTax = 'Estimated interest, before tax';
  static const eachMonthBeforeTax = 'Estimated each month, before tax';
  static const youGetBack = 'Estimated back at maturity';
  static const estimateNote =
      'An estimate, not guaranteed. Only interest that arrives counts as '
      'income.';
  static const add = 'Add';
  static const badRate = 'Enter a rate, such as 10.5.';
  static const needRate = 'Enter the rate, such as 10.5.';
  static const needBank = 'Enter the bank, such as KCB.';
  static String months(int n) => n == 1 ? '1 month' : '$n months';
  static String fixedName(String bank) => '$bank fixed deposit';
  static String variable(String rate) => '~$rate variable';
  static String fixed(String rate, String maturity) =>
      '$rate fixed · matures $maturity';
  static const locked = 'Locked until maturity · not in On hand';
  static const interestKind = 'Interest';
  static const simple = 'Simple';
  static const compound = 'Compound';
  static const addedEvery = 'Added to the balance';
  static String every(Compounding c) => switch (c) {
    Compounding.daily => 'Daily',
    Compounding.monthly => 'Monthly',
    Compounding.quarterly => 'Quarterly',
    Compounding.yearly => 'Yearly',
  };
}

/// Terms a fixed deposit is offered for, in months.
const fixedDepositTerms = [1, 3, 6, 9, 12, 18, 24, 36];

/// A rate field: a yearly percentage, empty allowed unless [required].
Widget rateField({
  required Key key,
  required TextEditingController controller,
  required String label,
  required VoidCallback onChanged,
  bool required = false,
}) => LabeledField(
  label: label,
  child: TextFormField(
    key: key,
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: const InputDecoration(suffixText: '%'),
    onChanged: (_) => onChanged(),
    validator: (text) {
      final rate = rateFrom(text ?? '');
      if (rate == null) return RateText.badRate;
      if (required && rate == 0) return RateText.needRate;
      return null;
    },
  ),
);

/// How a rate's interest is counted (HX-42): simple, or compound and how
/// often it is added to the balance. Simple is the default.
class InterestKindFields extends StatelessWidget {
  const InterestKindFields({
    required this.kind,
    required this.compounding,
    required this.onKind,
    required this.onCompounding,
    super.key,
  });

  final InterestKind kind;
  final Compounding compounding;
  final ValueChanged<InterestKind> onKind;
  final ValueChanged<Compounding> onCompounding;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LabeledField(
        label: RateText.interestKind,
        child: ChoiceMenu<InterestKind>(
          key: const Key('rate-kind'),
          name: RateText.interestKind,
          expand: true,
          options: const [
            (InterestKind.simple, RateText.simple),
            (InterestKind.compound, RateText.compound),
          ],
          value: kind,
          itemKey: (k) => Key('rate-kind-${k.name}'),
          onChanged: onKind,
        ),
      ),
      if (kind == InterestKind.compound) ...[
        const SizedBox(height: Layout.cardGap),
        LabeledField(
          label: RateText.addedEvery,
          child: ChoiceMenu<Compounding>(
            key: const Key('rate-compounding'),
            name: RateText.addedEvery,
            expand: true,
            options: [
              for (final c in Compounding.values) (c, RateText.every(c)),
            ],
            value: compounding,
            itemKey: (c) => Key('rate-compounding-${c.name}'),
            onChanged: onCompounding,
          ),
        ),
      ],
    ],
  );
}

/// A money market fund's current yield, when it was last set, and about a
/// month's interest on [balanceMinor] before and after withholding tax.
class YieldFields extends StatelessWidget {
  const YieldFields({
    required this.controller,
    required this.balanceMinor,
    required this.setAt,
    required this.onChanged,
    super.key,
  });

  final TextEditingController controller;
  final int balanceMinor;

  /// When the yield was last set; null when it never was.
  final DateTime? setAt;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall!
        .copyWith(color: PesaColors.of(context).textMuted);
    final rate = rateFrom(controller.text) ?? 0;
    final setAt = this.setAt;
    final estimate = MonthlyEstimate(
      balanceMinor: balanceMinor,
      basisPoints: rate,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        rateField(
          key: const Key('account-yield'),
          controller: controller,
          label: RateText.currentYield,
          onChanged: onChanged,
        ),
        const SizedBox(height: 4),
        Text(
          RateText.yieldHint(
            setAt == null ? null : dayLabel(CalendarDate.local(setAt)),
          ),
          style: muted,
        ),
        if (rate > 0 && balanceMinor > 0) ...[
          const SizedBox(height: 12),
          FigureBox(
            key: const Key('yield-estimate'),
            rows: [
              (
                RateText.monthBeforeTax,
                shownMoney(context, estimate.grossMinor),
              ),
              (
                RateText.withholding(withholdingBasisPoints),
                '−${shownMoney(context, estimate.taxMinor)}',
              ),
              (RateText.monthNet, shownMoney(context, estimate.netMinor)),
            ],
          ),
          const SizedBox(height: 4),
          Text(RateText.estimateNote, style: muted),
        ],
      ],
    );
  }
}

/// A fixed deposit's rate, start, term and how interest is paid, with when
/// it matures and what it pays on [amountMinor].
class FixedDepositFields extends StatelessWidget {
  const FixedDepositFields({
    required this.rate,
    required this.amountMinor,
    required this.start,
    required this.termMonths,
    required this.paidMonthly,
    required this.today,
    required this.onChanged,
    required this.onStart,
    required this.onTerm,
    required this.onPaidMonthly,
    super.key,
  });

  final TextEditingController rate;
  final int amountMinor;
  final CalendarDate start;
  final int termMonths;
  final bool paidMonthly;
  final CalendarDate today;
  final VoidCallback onChanged;
  final ValueChanged<CalendarDate> onStart;
  final ValueChanged<int> onTerm;
  final ValueChanged<bool> onPaidMonthly;

  @override
  Widget build(BuildContext context) {
    final basisPoints = rateFrom(rate.text) ?? 0;
    final terms = FixedDepositTerms(
      amountMinor: amountMinor,
      basisPoints: basisPoints,
      start: start,
      termMonths: termMonths,
      paidMonthly: paidMonthly,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        rateField(
          key: const Key('fixed-rate'),
          controller: rate,
          label: RateText.fixedRate,
          onChanged: onChanged,
          required: true,
        ),
        const SizedBox(height: Layout.cardGap),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DateField(
                key: const Key('fixed-start'),
                label: RateText.start,
                value: start,
                firstDate: CalendarDate(today.year - 10, 1, 1),
                lastDate: today.addDays(365),
                onChanged: (d) {
                  if (d != null) onStart(d);
                },
              ),
            ),
            const SizedBox(width: Layout.cardGap),
            Expanded(
              child: LabeledField(
                label: RateText.term,
                child: ChoiceMenu<int>(
                  key: const Key('fixed-term'),
                  name: RateText.term,
                  expand: true,
                  options: [
                    for (final m in {...fixedDepositTerms, termMonths})
                      (m, RateText.months(m)),
                  ],
                  value: termMonths,
                  itemKey: (m) => Key('fixed-term-$m'),
                  onChanged: onTerm,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: Layout.cardGap),
        LabeledField(
          label: RateText.interestPaid,
          child: ChoiceMenu<bool>(
            key: const Key('fixed-paid'),
            name: RateText.interestPaid,
            expand: true,
            options: const [
              (false, RateText.atMaturity),
              (true, RateText.monthly),
            ],
            value: paidMonthly,
            itemKey: (m) => Key('fixed-paid-$m'),
            onChanged: onPaidMonthly,
          ),
        ),
        const SizedBox(height: 12),
        FigureBox(
          key: const Key('fixed-summary'),
          rows: [
            (RateText.matures, dateLabel(terms.maturity)),
            if (paidMonthly) ...[
              (
                RateText.eachMonthBeforeTax,
                shownMoney(context, terms.monthlyInterestMinor),
              ),
              (
                RateText.withholding(terms.withholdingBasisPoints),
                '−${shownMoney(context, withholdingOn(terms.monthlyInterestMinor, basisPoints: terms.withholdingBasisPoints))}',
              ),
            ] else ...[
              (
                RateText.interestBeforeTax,
                shownMoney(context, terms.interestMinor),
              ),
              (
                RateText.withholding(terms.withholdingBasisPoints),
                '−${shownMoney(context, terms.taxMinor)}',
              ),
            ],
            (
              RateText.youGetBack,
              shownMoney(context, terms.backAtMaturityMinor),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          RateText.estimateNote,
          style: Theme.of(context).textTheme.bodySmall!
              .copyWith(color: PesaColors.of(context).textMuted),
        ),
      ],
    );
  }
}

/// What My accounts says of a savings account's rate: `~11.2% variable`
/// for a money market fund, `10.5% fixed · matures 1 Jun 2027` for a fixed
/// deposit; null when none is set.
String? rateLine(AccountType type, AccountRate? rate) {
  if (rate == null) return null;
  final percent = ratePercent(rate.basisPoints);
  if (type == AccountType.fixedDeposit) {
    final terms = rate.termsOn(0);
    return terms == null
        ? '$percent fixed'
        : RateText.fixed(percent, dateLabel(terms.maturity));
  }
  return type == AccountType.moneyMarket ? RateText.variable(percent) : null;
}
