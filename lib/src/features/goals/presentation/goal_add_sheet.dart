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

/// Opens "Withdraw from [goal]": an amount taken off what is saved, with
/// Undo.
Future<void> showGoalWithdrawSheet(BuildContext context, SavingsGoal goal) =>
    showAppSheet<void>(
      context: context,
      builder: (context) => GoalAddSheet(goal: goal, withdraw: true),
    );

/// An amount added to, or with [withdraw] taken from, what [goal] has
/// saved. A goal kept in a savings pocket follows that pocket, so it says
/// where to put or take the money instead.
class GoalAddSheet extends ConsumerStatefulWidget {
  const GoalAddSheet({required this.goal, this.withdraw = false, super.key});

  final SavingsGoal goal;

  /// Takes money out rather than putting it in.
  final bool withdraw;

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

    final out = widget.withdraw;
    await put(goal.savedMinor + (out ? -amount : amount));
    if (mounted) Navigator.of(context).pop();
    showNoteOn(
      messenger,
      out
          ? 'Withdrew $shown from ${goal.name}'
          : 'Added $shown to ${goal.name}',
      action: 'Undo',
      onAction: () => put(goal.savedMinor),
    );
  }

  @override
  Widget build(BuildContext context) {
    final goal = widget.goal;
    final out = widget.withdraw;
    final title = out ? 'Withdraw from ${goal.name}' : 'Add to ${goal.name}';
    final backing = goal.backing;
    if (backing != null) {
      return SheetBody(
        title: title,
        children: [
          Text(
            '${goal.name} follows ${backing.pocketName} in '
            '${backing.accountName}. Money you '
            '${out ? 'take out' : 'put'} there shows here.',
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
        title: title,
        children: [
          AmountField(
            key: const Key('goal-add-amount'),
            controller: _amount,
            label: 'Amount',
            currency: goal.currency,
            requireAmount: true,
            autofocus: true,
            // No more out than is saved.
            validator: out
                ? (amount) => amount > goal.savedMinor
                      ? 'Only ${shownMoney(context, goal.savedMinor, currency: goal.currency)} saved.'
                      : null
                : null,
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('goal-add-save'),
            onPressed: _busy ? null : _add,
            child: Text(out ? 'Withdraw' : 'Add'),
          ),
        ],
      ),
    );
  }
}
