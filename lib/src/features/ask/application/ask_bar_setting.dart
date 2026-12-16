import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/app_settings_repository.dart';
import 'ask_settings.dart';

/// "Show Ask" (D-2): the one app-wide switch for Ask's ways in — the Ask
/// bar over Home, Activity and Today, the Ask button and "Ask about" links.
///
/// It replaces two older switches, `ask.showBar` (app) and
/// `ask.settings.show` (per space). The first read keeps what the person
/// effectively had (03 D-2): someone who set the bar switch keeps Ask only
/// if it and Personal's Show Ask were both on; someone who never touched it
/// saw Ask through the button and links, so keeps Personal's Show Ask (on
/// unless turned off). Written once to [settingsKey]; the older keys are
/// left in place, unread.
class ShowAskBarController extends AsyncNotifier<bool> {
  static const settingsKey = 'ask.show';
  static const legacyBarKey = 'ask.showBar';

  @override
  Future<bool> build() async {
    final repo = ref.read(mainSettingsRepositoryProvider);
    final saved = (await repo.readJson(settingsKey))?['value'];
    if (saved is bool) return saved;
    final bar = (await repo.readJson(legacyBarKey))?['value'];
    final show = AskSettings.fromJson(await repo.readJson(AskSettings.key))
        .show;
    final merged = bar is bool ? bar && show : show;
    await _write(merged);
    return merged;
  }

  Future<void> set(bool value) async {
    await _write(value);
    state = AsyncData(value);
  }

  Future<void> _write(bool value) =>
      ref.read(mainSettingsRepositoryProvider).writeJson(settingsKey, {
        'value': value,
        'changedAt': ref.read(clockProvider)().toUtc().toIso8601String(),
      });
}

final showAskBarProvider = AsyncNotifierProvider<ShowAskBarController, bool>(
  ShowAskBarController.new,
);
