import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/ask_bar_setting.dart';
import 'ask_strings.dart';

/// Settings › App settings › AI assistant: "Show Ask", the one app-wide
/// switch (D-2).
class ShowAskBarTile extends ConsumerWidget {
  const ShowAskBarTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(showAskBarProvider).value;
    return SwitchListTile.adaptive(
      key: const Key('profile-show-ask-bar'),
      title: const Text(AskStrings.showAsk),
      subtitle: const Text('Ask questions about your money from Home'),
      value: on ?? false,
      onChanged: on == null
          ? null
          : (value) => ref.read(showAskBarProvider.notifier).set(value),
    );
  }
}
