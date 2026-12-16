import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/insights/insights_summary.dart';
import '../../../shared/widgets/amounts_hidden.dart';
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
      child: Padding(
        padding: const EdgeInsets.all(Layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _amount(context, costs.costsMinor),
              style: AppTypography.headlineFigure(theme.colorScheme.onSurface),
            ),
            const SizedBox(height: 4),
            Text(
              'Included in your expenditure of '
              '${shownMoney(context, current.spendingMinor, withCurrency: true)}',
              style: theme.textTheme.bodyMedium!.copyWith(
                color: PesaColors.of(context).textMuted,
              ),
            ),
            const SizedBox(height: 8),
            for (final g in costs.costGroups)
              if (g.amountMinor != 0) _Line(g.label, g.amountMinor),
          ],
        ),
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
      child: Padding(
        padding: const EdgeInsets.all(Layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (label, minor) in b.lines) _Line(label, minor),
            const Divider(),
            _Line('Total expenditure', b.totalMinor),
          ],
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.minor);

  final String label;
  final int minor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
            Text(
              _amount(context, minor),
              style: AppTypography.rowAmount(theme.colorScheme.onSurface),
            ),
          ],
        ),
      ),
    );
  }
}
