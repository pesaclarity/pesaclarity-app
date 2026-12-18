import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/goals/savings_goal.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/states.dart';
import '../application/goal_actions.dart';
import '../application/goals_aside_providers.dart';
import '../application/goals_overview_provider.dart';

/// Opens "Add to [goal]": an amount put on top of what is saved, with Undo.
Future<void> showGoalAddSheet(BuildContext context, SavingsGoal goal) =>
    showAppSheet<void>(
      context: context,
      builder: (context) => GoalAddSheet(goal: goal),
    );

/// An amount added to what [goal] has saved. A goal kept in a savings
/// pocket follows that pocket, so it says where to put the money instead.
class GoalAddSheet extends ConsumerStatefulWidget {
  const GoalAddSheet({required this.goal, super.key});

  final SavingsGoal goal;

  @override
  ConsumerState<GoalAddSheet> createState() => _GoalAddSheetState();
}

class _GoalAddSheetState extends ConsumerState<GoalAddSheet> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  var _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final goal = widget.goal;
    final amount = AmountField.amountFrom(_amount.text)!;
    final container = ProviderScope.containerOf(context, listen: false);
    final messenger = ScaffoldMessenger.of(context);
    final shown = shownMoney(context, amount, currency: goal.currency);
    Future<void> put(int savedMinor) async {
      await container.read(goalActionsProvider).setSaved(goal, savedMinor);
      // A new saved amount starts afresh after a dip left as it is.
      final kept = container.read(keptAsideProvider);
      if (kept.value?.isKept(goal.id) ?? false) {
        await container.read(keptAsideProvider.notifier).savedChanged(goal.id);
      }
      refreshGoals(container);
    }

    await put(goal.savedMinor + amount);
    if (mounted) Navigator.of(context).pop();
    showNoteOn(
      messenger,
      'Added $shown to ${goal.name}',
      action: 'Undo',
      onAction: () => put(goal.savedMinor),
    );
  }

  @override
  Widget build(BuildContext context) {
    final goal = widget.goal;
    final backing = goal.backing;
    if (backing != null) {
      return SheetBody(
        title: 'Add to ${goal.name}',
        children: [
          Text(
            '${goal.name} follows ${backing.pocketName} in '
            '${backing.accountName}. Money you put there shows here.',
            key: const Key('goal-add-follows'),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Done'),
          ),
        ],
      );
    }
    return Form(
      key: _form,
      child: SheetBody(
        title: 'Add to ${goal.name}',
        children: [
          AmountField(
            key: const Key('goal-add-amount'),
            controller: _amount,
            label: 'Amount',
            currency: goal.currency,
            requireAmount: true,
            autofocus: true,
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('goal-add-save'),
            onPressed: _busy ? null : _add,
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }
}
