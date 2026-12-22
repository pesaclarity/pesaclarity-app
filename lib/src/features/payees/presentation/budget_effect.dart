import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../theme/pesa_colors.dart';
import '../../plan/application/plan_providers.dart';

/// Under money out: what its day-to-day budget has used that month, such as
/// `Groceries · 8,200 of 12,000` and `3,800 left`, with a way to it on Plan.
/// Nothing when its category has no budget that month.
class BudgetEffect extends ConsumerWidget {
  const BudgetEffect({
    required this.categoryId,
    required this.categoryName,
    required this.occurredAt,
    required this.currency,
    super.key,
  });

  final int categoryId;
  final String categoryName;
  final DateTime occurredAt;
  final String currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = CalendarDate.local(occurredAt).yearMonth;
    final view = ref.watch(planViewProvider(month)).value;
    if (view == null) return const SizedBox.shrink();
    final category = view.plan.categories[categoryId];
    if (category == null || !category.isDailySpending) {
      return const SizedBox.shrink();
    }
    final row = view.categoryRows
        .where((r) => r.categoryId == categoryId && r.plannedMinor > 0)
        .firstOrNull;
    if (row == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    String plain(int minor) =>
        shownMoney(context, minor, currency: currency, withCurrency: false);
    final over = row.actualMinor - row.plannedMinor;
    return Padding(
      key: Key('budget-effect-$categoryId'),
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$categoryName · ${plain(row.actualMinor)} of '
                  '${plain(row.plannedMinor)}',
                  style: theme.textTheme.bodyMedium!.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                key: const Key('budget-effect-plan'),
                onPressed: () {
                  ref.read(planMonthProvider.notifier).show(month);
                  Navigator.of(context).pop();
                  context.go(AppRoutes.plan);
                },
                child: const Text('See in Plan'),
              ),
            ],
          ),
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: (row.actualMinor / row.plannedMinor).clamp(0.0, 1.0),
              minHeight: 6,
              color: over > 0 ? theme.colorScheme.error : colors.successText,
              backgroundColor: colors.border,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            over > 0 ? 'Over by ${plain(over)}' : '${plain(-over)} left',
            style: theme.textTheme.bodySmall!.copyWith(
              color: over > 0 ? theme.colorScheme.error : colors.textMuted,
              fontWeight: over > 0 ? FontWeight.w500 : null,
            ),
          ),
        ],
      ),
    );
  }
}
