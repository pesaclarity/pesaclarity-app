import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_block.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../spaces/application/spaces_providers.dart';
import '../application/ask_bar_setting.dart';
import '../application/ask_providers.dart';
import '../application/ask_settings.dart';
import 'ask_model_card.dart';
import 'ask_strings.dart';

/// Ask's settings for the open space, as Ledger groups.
class AskSettingsScreen extends ConsumerWidget {
  const AskSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final space = ref.watch(activeSpaceProvider);
    final settings =
        ref.watch(askSettingsProvider).value ?? const AskSettings();
    final controller = ref.read(askSettingsProvider.notifier);
    // Small red text: brand red in light, brightened in dark.
    final danger = theme.colorScheme.error;
    return Scaffold(
      appBar: AppBar(title: const Text(AskStrings.settings)),
      // Ledger lines run to the edges; rows keep the gutter themselves.
      body: ListTileTheme.merge(
        contentPadding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
        child: ListView(
          padding: ledgerScreenList(context).copyWith(top: 8),
          children: [
            ...ledgerBlock(null, [
              SwitchListTile.adaptive(
                key: const Key('ask-show'),
                title: const Text(AskStrings.showAsk),
                subtitle: const Text(AskStrings.showAskDetail),
                // The one app-wide Show Ask (D-2), the same as in Settings.
                value: ref.watch(showAskBarProvider).value ?? false,
                onChanged: (v) => ref.read(showAskBarProvider.notifier).set(v),
              ),
              SwitchListTile.adaptive(
                key: const Key('ask-save'),
                title: const Text(AskStrings.saveConversations),
                subtitle: const Text(AskStrings.saveConversationsDetail),
                value: settings.save,
                onChanged: (v) => controller.save(settings.copyWith(save: v)),
              ),
              ChoiceTile<AskKeepFor>(
                title: const Text(AskStrings.keepFor),
                subtitle: const Text(AskStrings.keepForDetail),
                enabled: settings.save,
                trailing: ChoiceMenu<AskKeepFor>(
                  key: const Key('ask-keep-for'),
                  name: AskStrings.keepFor,
                  options: [
                    for (final k in AskKeepFor.values)
                      (k, AskStrings.keepForLabels[k.name]!),
                  ],
                  value: settings.keepFor,
                  itemKey: (k) => Key('ask-keep-${k.name}'),
                  onChanged: (k) async {
                    await controller.save(settings.copyWith(keepFor: k));
                    final keep = k.duration;
                    if (keep != null) {
                      await ref
                          .read(askHistoryActionsProvider)
                          .purgeBefore(
                            ref.read(clockProvider)().subtract(keep),
                          );
                    }
                  },
                ),
              ),
              SwitchListTile.adaptive(
                key: const Key('ask-charts'),
                title: const Text(AskStrings.chartsInAnswers),
                subtitle: const Text(AskStrings.chartsDetail),
                value: settings.charts,
                onChanged: (v) => controller.save(settings.copyWith(charts: v)),
              ),
            ]),
            const AskAnswersSection(),
            const SizedBox(height: 24),
            ...ledgerBlock(null, [
              ListTile(
                key: const Key('ask-conversations-row'),
                title: const Text(AskStrings.conversations),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push(AppRoutes.askConversations),
              ),
              ListTile(
                key: const Key('ask-delete-all'),
                title: Text(
                  AskStrings.deleteAll,
                  style: TextStyle(color: danger),
                ),
                subtitle: Text(AskStrings.deleteAllDetail(space.name)),
                onTap: () async {
                  final sure = await confirmDelete(
                    context,
                    title: AskStrings.deleteAllQuestion,
                    body: AskStrings.deleteAllBody(space.name),
                  );
                  if (!sure) return;
                  await ref.read(askHistoryActionsProvider).deleteAll();
                  ref.read(askControllerProvider.notifier).startNew();
                },
              ),
            ]),
            LedgerBlockNote(
              '${AskStrings.keepFor}: '
              '${AskStrings.keepForLabels.values.join(', ')}. '
              '${AskStrings.settingsFootnote}',
            ),
          ],
        ),
      ),
    );
  }
}
