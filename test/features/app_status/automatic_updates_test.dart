import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/features/app_status/application/automatic_updates.dart';
import 'package:pesaclarity/src/features/app_status/presentation/automatic_updates_tile.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import 'app_status_fakes.dart';

void main() {
  test('Update automatically is on when nothing is saved', () async {
    final container = ProviderContainer(
      overrides: [
        mainSettingsRepositoryProvider.overrideWithValue(MemorySettings()),
      ],
    );
    addTearDown(container.dispose);
    expect(await container.read(automaticUpdatesProvider.future), isTrue);
  });

  testWidgets('the switch turns it off and saves it', (tester) async {
    final settings = MemorySettings();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          mainSettingsRepositoryProvider.overrideWithValue(settings),
          clockProvider.overrideWithValue(() => testNow),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: AutomaticUpdatesTile()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Update automatically'), findsOneWidget);
    expect(
      find.text(
        'Download small fixes in the background. They apply next time you '
        'open the app',
      ),
      findsOneWidget,
    );
    final tile = find.byType(SwitchListTile);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    expect(
      settings.values[AutomaticUpdatesController.settingsKey]?['value'],
      isFalse,
    );
  });
}
