import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../savings/presentation/savings_prompt_card.dart' show AskCard;
import '../application/leftover_repayments.dart';

/// One card per repayment bill whose loan is gone, asking whether to
/// remove it. Nothing when there are none.
class LeftoverRepaymentCards extends ConsumerWidget {
  const LeftoverRepaymentCards({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bills = ref.watch(leftoverRepaymentsProvider).value ?? const [];
    if (bills.isEmpty) return const SizedBox.shrink();
    final actions = ref.read(leftoverRepaymentActionsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final bill in bills)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AskCard(
              key: Key('leftover-repayment-${bill.id}'),
              attached: false,
              title: '${bill.name}: its loan is gone.',
              body: 'Remove this repayment?',
              primary: FilledButton(
                key: Key('leftover-repayment-remove-${bill.id}'),
                onPressed: () => actions.remove(bill.id),
                child: const Text('Remove'),
              ),
              secondary: OutlinedButton(
                key: Key('leftover-repayment-keep-${bill.id}'),
                onPressed: () => actions.keep(bill.id),
                child: const Text('Keep'),
              ),
            ),
          ),
      ],
    );
  }
}
