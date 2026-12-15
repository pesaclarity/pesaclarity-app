import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../domain/tax/tax_obligations.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/sections.dart';
import '../../../theme/pesa_colors.dart';
import '../application/tax_obligations_providers.dart';
import 'tax_amendment_controls.dart';
import 'tax_filing_controls.dart';

/// What the obligations section says (doc 15 §D.2).
abstract final class ObligationText {
  static const title = 'Obligations';
  static const problemsTitle = 'Allocations to check';
  static String problem(String kept, String counted, String why) =>
      '$kept allocated, $counted counted: the payment $why';
  static const verify = 'Verify with KRA';
  static String keep(String month) =>
      'Keep $month Turnover Tax as an obligation';
  static String kind(ObligationKind k) => switch (k) {
    ObligationKind.tot => 'Turnover Tax',
    ObligationKind.vat => 'VAT',
    ObligationKind.instalment => 'Instalment tax',
    ObligationKind.income => 'Income tax',
    ObligationKind.wht => 'Withholding tax',
  };
  static String detail(ObligationRow o, String left) =>
      'Due ${shortDate(o.dueOn)} · left $left · tax pack ${o.packVersion}'
      '${o.filed ? ' · ${filed(o)}' : ''} · $verify';

  /// `filed 12 Jun 2026 · KRA ack KRA2026…` (mockup 09 D, schema 87).
  static String filed(ObligationRow o) => [
    o.filedOn == null
        ? 'filed'
        : 'filed ${shortDate(o.filedOn!)} ${o.filedOn!.year}',
    if (o.acknowledgement case final a?) 'KRA ack $a',
  ].join(' · ');
  static const payments = 'Payments to KRA';
  static String unallocated(String money) =>
      'Not allocated: $money, kept as a credit until you allocate it';
  static const allocate = 'Allocate';
  static const allocateTitle = 'Allocate this payment';
  static const oldestFirst =
      'Suggested: the oldest obligation first. Check it before you confirm.';
  static String credit(String money) => 'Kept as a credit: $money';
  static const confirm = 'Confirm';
  static const cancel = 'Cancel';
  static const nothingOpen = 'No open obligation: the payment stays a credit.';
  static const creditTotal = 'Credit carried';
  static String whatKind(String name) => 'What kind of income is $name?';
  static const whatKindWhy =
      'Turnover Tax depends on it. We ask rather than guess.';
  static const neverMadeUp =
      'The app never makes up eTIMS numbers, QR codes or KRA '
      'authorisation: those come from KRA only.';
}

/// Obligations with their pack version, KRA payments to allocate, and
/// income categories to classify, each figure marked "Verify with KRA".
class TaxObligationsSection extends ConsumerWidget {
  const TaxObligationsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(obligationsViewProvider).value;
    if (view == null) return const SizedBox.shrink();
    final colors = PesaColors.of(context);
    final actions = ref.read(obligationActionsProvider);
    String money(int minor) =>
        '${BaseCurrency.code} ${shownMoney(context, minor, withCurrency: false)}';
    final open = [
      for (final p in view.payments)
        if (p.unallocatedMinor > 0) p,
    ];
    return Column(
      key: const Key('tax-obligations'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(ObligationText.title),
        for (final c in view.unclassed)
          Card(
            key: Key('income-class-${c.id}'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ObligationText.whatKind(c.name),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    ObligationText.whatKindWhy,
                    style: TextStyle(color: colors.textMuted),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final k in IncomeClass.values)
                        OutlinedButton(
                          key: Key('income-class-${c.id}-${k.name}'),
                          onPressed: () => actions.setIncomeClass(c.id, k),
                          child: Text(k.label),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        if (view.canKeepLastMonth)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: OutlinedButton(
              key: const Key('tax-keep-tot'),
              onPressed: actions.keepLastMonthTot,
              child: Text(ObligationText.keep(monthName(view.lastMonth))),
            ),
          ),
        for (final o in view.obligations) ...[
          LabelValueRow(
            key: Key('tax-obligation-${o.id}'),
            label: '${ObligationText.kind(o.kind)} ${o.period}',
            value: money(o.amountMinor),
            detail: ObligationText.detail(o, money(o.leftMinor)),
          ),
          FiledControl(
            obligation: o,
            name: '${ObligationText.kind(o.kind)} ${o.period}',
          ),
          AmendmentControl(
            obligation: o,
            name: '${ObligationText.kind(o.kind)} ${o.period}',
          ),
        ],
        if (view.problems.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            ObligationText.problemsTitle,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (final p in view.problems)
            Text(
              ObligationText.problem(
                money(p.keptMinor),
                money(p.countedMinor),
                p.reason,
              ),
              key: Key('tax-allocation-problem-${p.allocationId}'),
              style: TextStyle(color: colors.textMuted),
            ),
        ],
        const InstalmentOfferCard(),
        if (open.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            ObligationText.payments,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          for (final p in open)
            LabelValueRow(
              key: Key('tax-payment-${p.transactionId}'),
              label: shortDate(p.day),
              value: money(p.amountMinor),
              detail: ObligationText.unallocated(money(p.unallocatedMinor)),
              onTap: () => _allocate(context, ref, p, money),
            ),
        ],
        if (view.creditMinor > 0)
          LabelValueRow(
            key: const Key('tax-credit'),
            label: ObligationText.creditTotal,
            value: money(view.creditMinor),
            detail: ObligationText.verify,
          ),
        const SizedBox(height: 8),
        Text(
          ObligationText.neverMadeUp,
          style: TextStyle(color: colors.textMuted),
        ),
      ],
    );
  }

  Future<void> _allocate(
    BuildContext context,
    WidgetRef ref,
    KraPayment payment,
    String Function(int) money,
  ) async {
    final actions = ref.read(obligationActionsProvider);
    final view = ref.read(obligationsViewProvider).value;
    final suggestion = await actions.suggest(payment);
    if (!context.mounted || view == null) return;
    final names = {
      for (final o in view.obligations)
        o.id: '${ObligationText.kind(o.kind)} ${o.period}',
    };
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text(ObligationText.allocateTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(ObligationText.oldestFirst),
            const SizedBox(height: 8),
            if (suggestion.parts.isEmpty)
              const Text(ObligationText.nothingOpen),
            for (final MapEntry(:key, :value) in suggestion.parts.entries)
              Text('${names[key]}: ${money(value)}'),
            if (suggestion.creditMinor > 0)
              Text(ObligationText.credit(money(suggestion.creditMinor))),
            const SizedBox(height: 8),
            const Text(ObligationText.verify),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(ObligationText.cancel),
          ),
          FilledButton(
            key: const Key('tax-allocate-confirm'),
            onPressed: suggestion.parts.isEmpty
                ? null
                : () => Navigator.pop(context, true),
            child: const Text(ObligationText.confirm),
          ),
        ],
      ),
    );
    if (yes == true) await actions.allocate(payment, suggestion.parts);
  }
}
