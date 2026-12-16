import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/features/ask/application/ask_bar_setting.dart';
import 'package:pesaclarity/src/features/ask/presentation/show_ask_bar_tile.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../app_status/app_status_fakes.dart';

void main() {
  test('Show Ask keeps Personal Show Ask when the bar was never set', () async {
    final container = ProviderContainer(
      overrides: [
        mainSettingsRepositoryProvider.overrideWithValue(MemorySettings()),
      ],
    );
    addTearDown(container.dispose);
    expect(await container.read(showAskBarProvider.future), isTrue);
  });

  Future<bool> merged(Map<String, Map<String, Object?>> stored) async {
    final settings = MemorySettings();
    for (final e in stored.entries) {
      await settings.writeJson(e.key, e.value);
    }
    final c = ProviderContainer(
      overrides: [
        mainSettingsRepositoryProvider.overrideWithValue(settings),
        clockProvider.overrideWithValue(() => testNow),
      ],
    );
    addTearDown(c.dispose);
    final value = await c.read(showAskBarProvider.future);
    // Written once under the new key; later reads use it.
    expect(settings.values[ShowAskBarController.settingsKey]?['value'], value);
    return value;
  }

  test('D-2 migration keeps the effective value', () async {
    expect(
      await merged({
        'ask.showBar': {'value': true},
      }),
      isTrue,
    );
    expect(
      await merged({
        'ask.showBar': {'value': false},
      }),
      isFalse,
    );
    expect(
      await merged({
        'ask.showBar': {'value': true},
        'ask.settings': {'show': false},
      }),
      isFalse,
    );
    expect(
      await merged({
        'ask.settings': {'show': false},
      }),
      isFalse,
    );
    expect(
      await merged({
        ShowAskBarController.settingsKey: {'value': false},
        'ask.showBar': {'value': true},
      }),
      isFalse,
    );
  });

  testWidgets('the switch turns it on and off and saves it', (tester) async {
    final settings = MemorySettings();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mainSettingsRepositoryProvider.overrideWithValue(settings),
          clockProvider.overrideWithValue(() => testNow),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: ShowAskBarTile()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Show Ask'), findsOneWidget);
    expect(
      find.text('Ask questions about your money from Home'),
      findsOneWidget,
    );
    final tile = find.byType(SwitchListTile);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    expect(
      settings.values[ShowAskBarController.settingsKey]?['value'],
      isFalse,
    );

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    expect(settings.values[ShowAskBarController.settingsKey]?['value'], isTrue);
  });
}
