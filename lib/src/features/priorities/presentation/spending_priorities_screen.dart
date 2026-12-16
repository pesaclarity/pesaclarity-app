import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/priorities/spending_priorities.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/sections.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/priorities_providers.dart';

/// Settings › Space settings › Spending priorities (Personal; 10): the
/// person sets Basic, Secondary or Luxuries per expense category. Nothing
/// is set by default. A rule applies from today unless "Apply to past
/// spending" is on; rules never rewrite a transaction.
class SpendingPrioritiesScreen extends ConsumerStatefulWidget {
  const SpendingPrioritiesScreen({super.key});

  @override
  ConsumerState<SpendingPrioritiesScreen> createState() =>
      _SpendingPrioritiesScreenState();
}

class _SpendingPrioritiesScreenState
    extends ConsumerState<SpendingPrioritiesScreen> {
  bool _past = false;

  @override
  Widget build(BuildContext context) {
    final categories = ref.watch(priorityCategoriesProvider);
    final set = ref.watch(categoryPrioritiesProvider).value ?? const {};
    Future<void> choose(({int id, String name}) c, SpendingPriority? p) =>
        setCategoryPriority(ref, c.id, p, past: _past);

    return Scaffold(
      appBar: AppBar(title: const Text('Spending priorities')),
      body: ListView(
        padding: Layout.screenList(context),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Text(
              'Choose how essential each category is. Unset stays '
              'Unclassified. Fees show as Financial costs, not here.',
              style: TextStyle(color: PesaColors.of(context).textMuted),
            ),
          ),
          GroupedSection(
            children: [
              SwitchListTile.adaptive(
                key: const Key('priorities-past'),
                title: const Text('Apply to past spending'),
                subtitle: const Text('Off: from today only'),
                value: _past,
                onChanged: (v) => setState(() => _past = v),
              ),
            ],
          ),
          const SectionLabel('Categories'),
          GroupedSection(
            children: [
              for (final c in categories)
                ChoiceTile<SpendingPriority?>(
                  key: Key('priority-${c.id}'),
                  title: Text(c.name),
                  trailing: ChoiceMenu<SpendingPriority?>(
                    name: '${c.name} priority',
                    options: [
                      (null, 'Unclassified'),
                      for (final p in SpendingPriority.values) (p, p.label),
                    ],
                    value: set[c.id],
                    onChanged: (p) => choose(c, p),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
