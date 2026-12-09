import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/automatic_updates.dart';

/// Profile › About: "Update automatically", in play builds with code push.
class AutomaticUpdatesTile extends ConsumerWidget {
  const AutomaticUpdatesTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(automaticUpdatesProvider).value;
    return SwitchListTile.adaptive(
      key: const Key('profile-update-automatically'),
      title: const Text('Update automatically'),
      subtitle: const Text(
        'Download small fixes in the background. They apply next time you '
        'open the app',
      ),
      value: on ?? true,
      onChanged: on == null
          ? null
          : (value) => ref.read(automaticUpdatesProvider.notifier).set(value),
    );
  }
}
