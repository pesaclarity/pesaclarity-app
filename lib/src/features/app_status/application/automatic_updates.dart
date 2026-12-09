import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/flavor.dart';
import '../../../core/time/clock.dart';
import '../../../data/repositories/app_settings_repository.dart';

/// Whether this build was made with PESACLARITY_SHOREBIRD=true. Tests
/// replace it.
final shorebirdBuiltProvider = Provider<bool>(
  (ref) => const bool.fromEnvironment('PESACLARITY_SHOREBIRD'),
);

/// Whether code push patches run here: a play build made with Shorebird.
final codePushActiveProvider = Provider<bool>(
  (ref) =>
      ref.watch(shorebirdBuiltProvider) &&
      ref.watch(appFlavorProvider) == AppFlavor.play,
);

/// "Update automatically": whether a code push patch downloads by itself.
/// On until the person turns it off.
class AutomaticUpdatesController extends AsyncNotifier<bool> {
  static const settingsKey = 'updates.automatic';

  @override
  Future<bool> build() async {
    final saved = await ref
        .read(mainSettingsRepositoryProvider)
        .readJson(settingsKey);
    final value = saved?['value'];
    return value is bool ? value : true;
  }

  Future<void> set(bool value) async {
    await ref.read(mainSettingsRepositoryProvider).writeJson(settingsKey, {
      'value': value,
      'changedAt': ref.read(clockProvider)().toUtc().toIso8601String(),
    });
    state = AsyncData(value);
  }
}

final automaticUpdatesProvider =
    AsyncNotifierProvider<AutomaticUpdatesController, bool>(
      AutomaticUpdatesController.new,
    );

/// Starts the app again from cold, so a downloaded patch loads. Android's
/// play build does it in MainActivity; elsewhere the app just closes.
/// Tests replace it.
final appColdRestartProvider = Provider<Future<void> Function()>(
  (ref) => coldRestart,
);

const _restartChannel = MethodChannel('com.pesaclarity.app/restart');

Future<void> coldRestart() async {
  try {
    await _restartChannel.invokeMethod<bool>('restart');
  } on MissingPluginException {
    await SystemNavigator.pop();
  } on PlatformException {
    await SystemNavigator.pop();
  }
}
