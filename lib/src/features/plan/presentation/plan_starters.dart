import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/time/calendar.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../../shared/widgets/states.dart';
import '../../currency/application/currency_controller.dart';
import '../application/plan_providers.dart';
import 'plan_item_sheet.dart';

/// A starter budget (v12): its name, monthly amount in shillings, and the
/// seeded category it watches.
typedef _Starter = (String name, int major, String categoryKey);

const _starters = <_Starter>[
  ('Food', 12000, 'groceries'),
  ('Transport', 4000, 'transport'),
  ('Rent', 18000, 'rent'),
];

/// Plan with no budgets yet: start with one, from New budget or a starter
/// that repeats monthly from [month]. Starters show only in shillings,
/// as their amounts are.
class PlanStarters extends ConsumerWidget {
  const PlanStarters({required this.month, super.key});

  final YearMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kes = ref.watch(baseCurrencyProvider) == 'KES';
    Future<void> start(_Starter s) async {
      final (name, major, key) = s;
      final messenger = ScaffoldMessenger.of(context);
      await ref
          .read(planActionsProvider)
          .addStarterBudget(
            name: name,
            categoryKey: key,
            amountMinor: major * 100,
            month: month,
          );
      refreshPlan(ref);
      showNoteOn(messenger, '$name budget added');
    }

    return EmptyAction(
      icon: Icons.calendar_month_outlined,
      title: 'No budgets yet',
      line: 'Start with one. Add detail when you need it.',
      action: 'Create budget',
      actionKey: const Key('plan-empty-new'),
      onAction: () => showPlanItemSheet(
        context,
        month: month,
        draft: const PlanItemDraft(purpose: PlanItemPurpose.budget),
      ),
      children: [
        if (kes) ...[
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in _starters)
                LedgerChip(
                  key: Key('plan-starter-${s.$3}'),
                  label: '${s.$1} · ${shownMoney(context, s.$2 * 100)}',
                  onPressed: () => start(s),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
