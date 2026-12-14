import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/consulting/retainer.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../application/client_providers.dart';

/// An engagement (mockup 06 A, B): budget against billed and collected in
/// one bar, hours, and expenses to recharge with their receipts. Only
/// invoices in the engagement's own currency count; nothing is converted.
class EngagementScreen extends ConsumerWidget {
  const EngagementScreen({required this.engagementId, super.key});

  final int engagementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(engagementProvider(engagementId));
    final v = loaded.value;
    final theme = Theme.of(context);
    if (v == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Engagement')),
        body: loaded.hasError
            ? ErrorView(
                'This engagement could not load.',
                onRetry: () => ref.invalidate(engagementProvider),
              )
            : const LoadingView(),
      );
    }
    final e = v.engagement;
    String m(int minor) => moneyText(minor, e.currency);
    final budget = v.budgetMinor <= 0 ? 1 : v.budgetMinor;
    final collected = (v.collectedMinor / budget).clamp(0.0, 1.0);
    final billed = (v.billedMinor / budget).clamp(0.0, 1.0);
    return Scaffold(
      appBar: AppBar(title: Text(e.name)),
      body: ListView(
        padding: Layout.screenList(context),
        children: [
          Text('${v.clientName} · ${e.currency} · fixed budget'),
          const SizedBox(height: 8),
          Card(
            key: const Key('engagement-money'),
            child: Padding(
              padding: const EdgeInsets.all(Layout.cardPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Budget'),
                  Text(m(v.budgetMinor), style: theme.textTheme.headlineSmall),
                  const SizedBox(height: 8),
                  Semantics(
                    label:
                        'Collected ${m(v.collectedMinor)}, billed '
                        '${m(v.billedMinor)} of ${m(v.budgetMinor)}',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Stack(
                        children: [
                          LinearProgressIndicator(value: billed, minHeight: 8),
                          LinearProgressIndicator(
                            value: collected,
                            minHeight: 8,
                            backgroundColor: Colors.transparent,
                            color: theme.colorScheme.tertiary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Collected ${m(v.collectedMinor)} · Billed, not paid '
                    '${m(v.billedMinor - v.collectedMinor)} · Left to bill '
                    '${m(v.leftToBillMinor)}',
                  ),
                ],
              ),
            ),
          ),
          const SectionTitle('Hours'),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(Layout.cardPadding),
              child: Column(
                children: [
                  LabelValueRow(
                    label: 'Logged',
                    value: '${hoursOf(v.loggedMinutes)} h',
                  ),
                  LabelValueRow(
                    label: 'Unbilled',
                    value: '${hoursOf(v.unbilledMinutes)} h',
                  ),
                  LabelValueRow(
                    key: const Key('engagement-pace'),
                    label: 'At current pace',
                    value: switch (v.runsOutOn) {
                      null => 'Too early to tell',
                      _ when v.billedMinor >= v.budgetMinor => 'Budget used',
                      final d => '~ ${shortDate(d)}',
                    },
                    detail: v.runsOutOn == null
                        ? 'Nothing billed yet'
                        : 'when the budget runs out',
                  ),
                ],
              ),
            ),
          ),
          if (v.unbilledMinutes > 0 && e.clientId != null)
            TextButton(
              key: const Key('engagement-bill'),
              onPressed: () =>
                  context.push(AppRoutes.consultingToInvoice(e.clientId!)),
              child: const Text('Bill unbilled time'),
            ),
          const SectionTitle('Expenses to recharge'),
          if (v.toRecharge.isEmpty)
            const EmptyNote('Nothing waiting to recharge.'),
          for (final x in v.toRecharge)
            ListTile(
              key: Key('engagement-expense-${x.id}'),
              title: Text(x.supplier),
              subtitle: Text(
                [
                  if (x.transactionId != null) 'linked to a transaction',
                  x.receiptDocumentId == null ? 'no receipt' : 'receipt ✓',
                ].join(' · '),
              ),
              trailing: Text(moneyText(x.amountMinor, x.currency)),
            ),
          if (v.toRecharge.any((x) => x.receiptDocumentId == null))
            Notice(
              '${v.toRecharge.where((x) => x.receiptDocumentId == null).length}'
              ' receipt missing. Add it from Expenses.',
            ),
          if (v.recharged.isNotEmpty) const SectionTitle('Invoiced'),
          for (final x in v.recharged)
            ListTile(
              title: Text(x.supplier),
              trailing: Text(moneyText(x.amountMinor, x.currency)),
            ),
          const SectionTitle('Retainer schedule'),
          if (v.retainer.isEmpty)
            const EmptyNote('No monthly retainer planned.'),
          for (final r in v.retainer)
            ListTile(
              key: Key('retainer-${r.period}'),
              title: Text(r.period),
              subtitle: Text(
                [
                  moneyText(r.amountMinor, r.currency),
                  ?r.invoiceNumber,
                ].join(' · '),
              ),
              trailing: Tag(
                r.status.label,
                tone: switch (r.status) {
                  RetainerStatus.paid => Tone.success,
                  RetainerStatus.sent => Tone.warning,
                  RetainerStatus.planned => Tone.info,
                },
              ),
            ),
          TextButton(
            key: const Key('retainer-plan'),
            onPressed: () => _planRetainer(context, ref, v),
            child: const Text('Plan a monthly retainer'),
          ),
          const Notice(
            'Each month is drafted from New invoice; you still press Issue. '
            'A planned month never changes once kept.',
          ),
        ],
      ),
    );
  }
}

Future<void> _planRetainer(
  BuildContext context,
  WidgetRef ref,
  EngagementView v,
) async {
  final amount = TextEditingController();
  final months = TextEditingController(text: '6');
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Plan a monthly retainer'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AmountField(
            key: const Key('retainer-amount'),
            controller: amount,
            label: 'Each month (${v.engagement.currency})',
            currency: v.engagement.currency,
          ),
          TextField(
            key: const Key('retainer-months'),
            controller: months,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Months, from next month',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('retainer-save'),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Plan'),
        ),
      ],
    ),
  );
  final minor = AmountField.amountFrom(
    amount.text,
    currency: v.engagement.currency,
  );
  final count = int.tryParse(months.text.trim());
  if (ok != true || minor == null || minor <= 0 || count == null) return;
  if (count < 1 || count > 36) return;
  final today = CalendarDate.local(ref.read(clockProvider)());
  await planRetainer(
    ref,
    v.engagement.id,
    from: today.yearMonth.next,
    months: count,
    amountMinor: minor,
    currency: v.engagement.currency,
  );
}
