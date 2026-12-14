import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../routing/app_routes.dart';
import '../../../shared/widgets/figures.dart';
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
          const SizedBox(height: 8),
          const Notice(
            'A retainer schedule is not kept yet; draft each month from '
            'New invoice.',
          ),
        ],
      ),
    );
  }
}
