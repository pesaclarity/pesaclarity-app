import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/insights/insights_summary.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/figures.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/insights_providers.dart';

String _amount(BuildContext context, int minor) =>
    shownMoney(context, minor, withCurrency: false);

/// Insights › Financial costs (11 §4): fees, charges and Fuliza fees, a
/// part of expenditure and never added to it.
class FinancialCostsCard extends StatelessWidget {
  const FinancialCostsCard(this.summary, {super.key});

  final InsightsSummary summary;

  @override
  Widget build(BuildContext context) {
    final current = summary.current;
    final costs = current.leakage;
    if (costs.costsMinor == 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Card(
      key: const Key('insights-financial-costs'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Layout.cardPadding,
              Layout.cardPadding,
              Layout.cardPadding,
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _amount(context, costs.costsMinor),
                  style: AppTypography.headlineFigure(
                    theme.colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Included in your expenditure of '
                  '${shownMoney(context, current.spendingMinor, withCurrency: true)}',
                  style: theme.textTheme.bodyMedium!.copyWith(
                    color: PesaColors.of(context).textMuted,
                  ),
                ),
              ],
            ),
          ),
          for (final g in costs.costGroups)
            if (g.amountMinor != 0)
              LabelValueRow(
                label: g.label,
                value: _amount(context, g.amountMinor),
              ),
        ],
      ),
    );
  }
}

/// Insights › Spending priorities (10): Basic, Secondary, Luxuries,
/// Unclassified and Financial costs, adding up to expenditure.
class PrioritiesCard extends ConsumerWidget {
  const PrioritiesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = ref.watch(priorityBreakdownProvider).value;
    if (b == null || b.totalMinor == 0) return const SizedBox.shrink();
    return Card(
      key: const Key('insights-priorities'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (label, minor) in b.lines)
            LabelValueRow(label: label, value: _amount(context, minor)),
          const Divider(height: 1),
          LabelValueRow(
            label: 'Total expenditure',
            value: _amount(context, b.totalMinor),
            strong: true,
          ),
        ],
      ),
    );
  }
}
