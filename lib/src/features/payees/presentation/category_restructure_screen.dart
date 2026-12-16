import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/categories/category_templates.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/category_restructure_providers.dart';

/// Settings › Categories › New category structure (07): what would change,
/// before anything does. Ids, records and budgets stay; nothing is
/// deleted; Friends and social joins Entertainment only if switched on.
class CategoryRestructureScreen extends ConsumerStatefulWidget {
  const CategoryRestructureScreen({super.key});

  @override
  ConsumerState<CategoryRestructureScreen> createState() =>
      _CategoryRestructureScreenState();
}

class _CategoryRestructureScreenState
    extends ConsumerState<CategoryRestructureScreen> {
  bool _merge = false;
  bool _busy = false;

  Future<void> _apply() async {
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await applyRestructure(ref, mergeFriends: _merge);
      messenger.showSnackBar(
        const SnackBar(content: Text('Category structure updated')),
      );
      navigator.pop();
    } on Object {
      messenger.showSnackBar(
        const SnackBar(
          content: ProblemNote('The structure could not be updated.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final async = ref.watch(restructurePreviewProvider);
    final lines = async.value;
    return Scaffold(
      appBar: AppBar(title: const Text('New category structure')),
      body: lines == null
          ? (async.hasError
                ? ErrorView(
                    'The preview could not load.',
                    onRetry: () => ref.invalidate(restructurePreviewProvider),
                  )
                : const LoadingView())
          : ListView(
              padding: Layout.screenList(context),
              children: [
                Text(
                  'Categories move under parents and seeded names update. '
                  'Every record, budget and id stays; nothing is deleted. '
                  'Your month total stays the same; a parent now also adds '
                  'up its subcategories.',
                  style: TextStyle(color: colors.textMuted),
                ),
                for (final action in RestructureAction.values)
                  if (lines.any(
                    (l) => l.change.action == action && !l.change.optional,
                  )) ...[
                    SectionLabel(_title(action)),
                    GroupedSection(
                      children: [
                        for (final l in lines)
                          if (l.change.action == action && !l.change.optional)
                            ListTile(
                              title: Text(l.change.label),
                              subtitle: _detail(l) == null
                                  ? null
                                  : Text(_detail(l)!),
                            ),
                      ],
                    ),
                  ],
                for (final l in lines)
                  if (l.change.optional) ...[
                    const SectionLabel('Optional'),
                    GroupedSection(
                      children: [
                        SwitchListTile.adaptive(
                          key: const Key('restructure-merge'),
                          title: Text(l.change.label),
                          subtitle: Text(_detail(l) ?? 'Can be undone'),
                          value: _merge,
                          onChanged: (v) => setState(() => _merge = v),
                        ),
                      ],
                    ),
                  ],
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('restructure-apply'),
                  onPressed: _busy || lines.isEmpty ? null : _apply,
                  child: const Text('Update structure'),
                ),
              ],
            ),
    );
  }

  static String _title(RestructureAction a) => switch (a) {
    RestructureAction.add => 'Added',
    RestructureAction.rename => 'Renamed',
    RestructureAction.moveUnder => 'Moved under a parent',
    RestructureAction.merge => 'Merged',
  };

  static String? _detail(RestructureLine l) {
    final parts = [
      if (l.transactions > 0)
        l.transactions == 1
            ? '1 transaction'
            : '${l.transactions} transactions',
      if (l.budgets > 0)
        l.budgets == 1 ? '1 budget stays' : '${l.budgets} budgets stay',
      if (l.parentBudgeted) 'Parent budget now includes this',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}
