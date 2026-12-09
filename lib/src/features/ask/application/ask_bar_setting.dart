import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/app_settings_repository.dart';

/// "Show Ask bar": whether the floating Ask bar shows over Home, Activity
/// and Today. Off until the person turns it on.
class ShowAskBarController extends AsyncNotifier<bool> {
  static const settingsKey = 'ask.showBar';

  @override
  Future<bool> build() async {
    final saved = await ref
        .read(mainSettingsRepositoryProvider)
        .readJson(settingsKey);
    final value = saved?['value'];
    return value is bool ? value : false;
  }

  Future<void> set(bool value) async {
    await ref.read(mainSettingsRepositoryProvider).writeJson(settingsKey, {
      'value': value,
      'changedAt': ref.read(clockProvider)().toUtc().toIso8601String(),
    });
    state = AsyncData(value);
  }
}

final showAskBarProvider = AsyncNotifierProvider<ShowAskBarController, bool>(
  ShowAskBarController.new,
);
