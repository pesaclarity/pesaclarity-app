import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/balance_visibility.dart';
import '../../../core/time/clock.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/client_providers.dart';
import 'retainer_link.dart';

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
    final colors = PesaColors.of(context);
    final hidden = AmountsHidden.of(context);
    String m(int minor) => moneyText(minor, e.currency);
    final budget = v.budgetMinor <= 0 ? 1 : v.budgetMinor;
    final collected = (v.collectedMinor / budget).clamp(0.0, 1.0);
    final billed = (v.billedMinor / budget).clamp(0.0, 1.0);
    final noReceipt = v.toRecharge
        .where((x) => x.receiptDocumentId == null)
        .length;
    // Ledger lines run to the screen's edges, so the list has no side
    // padding; the rows keep the gutter themselves.
    return Scaffold(
      appBar: AppBar(title: Text(e.name)),
      body: ListTileTheme(
        data: const ListTileThemeData(
          contentPadding: EdgeInsets.symmetric(horizontal: ledgerGutter),
        ),
        child: ListView(
          padding: EdgeInsets.only(bottom: Layout.listEnd(context)),
          children: [
            LedgerPadded(
              top: 8,
              Text(
                '${v.clientName} · ${e.currency} · fixed budget',
                style: theme.textTheme.bodyMedium!.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ),
            Column(
              key: const Key('engagement-money'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LedgerHero(
                  label: 'Budget',
                  minor: v.budgetMinor,
                  currency: e.currency,
                ),
                LedgerPadded(
                  top: 12,
                  Semantics(
                    label:
                        'Collected ${m(v.collectedMinor)}, billed '
                        '${m(v.billedMinor)} of ${m(v.budgetMinor)}',
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: Stack(
                        children: [
                          LinearProgressIndicator(
                            value: billed,
                            minHeight: 6,
                            color: colors.textMuted,
                            backgroundColor: colors.selected,
                          ),
                          LinearProgressIndicator(
                            value: collected,
                            minHeight: 6,
                            backgroundColor: Colors.transparent,
                            color: colors.success,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                LedgerPadded(
                  top: 10,
                  Text(
                    maskAmountsIf(
                      hidden,
                      'Collected ${m(v.collectedMinor)} · Billed, not paid '
                      '${m(v.billedMinor - v.collectedMinor)} · Left to bill '
                      '${m(v.leftToBillMinor)}',
                    ),
                    style: theme.textTheme.bodyMedium!.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
            const LedgerSection('Hours'),
            ...ledgerLines([
              LedgerRow(
                title: 'Logged',
                value: '${hoursOf(v.loggedMinutes)} h',
              ),
              LedgerRow(
                title: 'Unbilled',
                value: '${hoursOf(v.unbilledMinutes)} h',
              ),
              LedgerRow(
                key: const Key('engagement-pace'),
                title: 'At current pace',
                subtitle: v.runsOutOn == null
                    ? 'Nothing billed yet'
                    : 'when the budget runs out',
                value: switch (v.runsOutOn) {
                  null => 'Too early to tell',
                  _ when v.billedMinor >= v.budgetMinor => 'Budget used',
                  final d => '~ ${shortDate(d)}',
                },
              ),
              if (v.unbilledMinutes > 0 && e.clientId != null)
                LedgerRow(
                  key: const Key('engagement-bill'),
                  icon: Icons.receipt_long_outlined,
                  tone: colors.link,
                  title: 'Bill unbilled time',
                  onTap: () =>
                      context.push(AppRoutes.consultingToInvoice(e.clientId!)),
                ),
            ]),
            const LedgerSection('Expenses to recharge'),
            if (v.toRecharge.isEmpty)
              const LedgerNote('Nothing waiting to recharge.'),
            ...ledgerLines([
              for (final x in v.toRecharge)
                LedgerRow(
                  key: Key('engagement-expense-${x.id}'),
                  title: x.supplier,
                  subtitle: [
                    if (x.transactionId != null) 'linked to a transaction',
                    x.receiptDocumentId == null ? 'no receipt' : 'receipt ✓',
                  ].join(' · '),
                  value: moneyText(x.amountMinor, x.currency),
                ),
            ]),
            if (noReceipt > 0)
              LedgerNote('$noReceipt receipt missing. Add it from Expenses.'),
            if (v.recharged.isNotEmpty) const LedgerSection('Invoiced'),
            ...ledgerLines([
              for (final x in v.recharged)
                LedgerRow(
                  title: x.supplier,
                  value: moneyText(x.amountMinor, x.currency),
                ),
            ]),
            const LedgerSection('Retainer schedule'),
            if (v.retainer.isEmpty)
              const LedgerNote('No monthly retainer planned.'),
            ...ledgerLines([
              for (final r in v.retainer)
                RetainerMonthRow(engagementId: e.id, month: r),
            ]),
            if (v.retainer.any((r) => r.linkedDraft))
              const LedgerPadded(
                top: 8,
                Notice(
                  RetainerLinkText.linked,
                  tone: Tone.success,
                  key: Key('retainer-linked'),
                ),
              ),
            if (v.retainer.isNotEmpty) const LedgerHair(),
            LedgerRow(
              key: const Key('retainer-plan'),
              icon: Icons.add,
              title: 'Plan a monthly retainer',
              chevron: false,
              onTap: () => _planRetainer(context, ref, v),
            ),
            const LedgerNote(
              'Each month is drafted from New invoice; you still press Issue. '
              'A planned month never changes once kept.',
            ),
          ],
        ),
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
