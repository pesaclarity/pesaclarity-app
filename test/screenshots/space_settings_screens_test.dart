// Settings in the Ledger design (approved in the Ledger artifact): the hub
// and the pages under it, with synthetic spaces, for the accessibility check
// and docs/audit/screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/domain/spaces/business_setup.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/profile/presentation/profile_screen.dart';
import 'package:pesaclarity/src/features/security/application/device_integrity_providers.dart';
import 'package:pesaclarity/src/features/security/data/device_integrity_checker.dart';
import 'package:pesaclarity/src/features/security/data/secure_store.dart';
import 'package:pesaclarity/src/features/security/domain/device_integrity.dart';
import 'package:pesaclarity/src/features/spaces/application/business_setup_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';

import '../helpers/fake_app_lock.dart';
import '../helpers/test_app.dart';
import 'harness.dart';

class _CleanPhone implements DeviceIntegrityChecker {
  const _CleanPhone();

  @override
  Future<DeviceIntegrityReport> check() async => DeviceIntegrityReport.clean;
}

Future<void> _settings(
  WidgetTester tester,
  Space space, {
  BusinessSells? sells,
  Widget screen = const ProfileScreen(),
}) async {
  final db = openTestDatabase();
  if (sells != null) {
    await tester.runAsync(
      () => DriftAppSettingsRepository(db).writeJson(
        BusinessSetupController.settingsKey,
        BusinessSetup(sells: sells).toJson(),
      ),
    );
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        ...appLockOverrides(store: MemorySecureStore()),
        deviceIntegrityCheckerProvider.overrideWithValue(const _CleanPhone()),
        activeSpaceProvider.overrideWithValue(space),
      ],
      child: shotApp(screen),
    ),
  );
  await settleFrames(tester);
  await snap(tester);
}

const _personal = Space(
  id: 'w1',
  name: 'Wanjiku personal',
  kind: SpaceKind.personal,
);
const _consulting = Space(
  id: 'k1',
  name: 'Kamau Advisory',
  kind: SpaceKind.business,
);
const _retail = Space(
  id: 'm1',
  name: 'Mama Mboga stall',
  kind: SpaceKind.business,
);

void main() {
  screenshot('settings-personal', (tester) => _settings(tester, _personal));
  screenshot(
    'settings-consulting',
    (tester) => _settings(tester, _consulting, sells: BusinessSells.services),
  );
  screenshot(
    'settings-retail',
    (tester) => _settings(tester, _retail, sells: BusinessSells.products),
  );
  screenshot(
    'settings-personal-space',
    (tester) =>
        _settings(tester, _personal, screen: const SettingsSpaceScreen()),
  );
  screenshot(
    'settings-consulting-space',
    (tester) => _settings(
      tester,
      _consulting,
      sells: BusinessSells.services,
      screen: const SettingsSpaceScreen(),
    ),
  );
  screenshot(
    'settings-retail-space',
    (tester) => _settings(
      tester,
      _retail,
      sells: BusinessSells.products,
      screen: const SettingsSpaceScreen(),
    ),
  );
  for (final (name, screen) in [
    ('settings-reminders', const SettingsRemindersScreen()),
    ('settings-privacy-security', const SettingsSafetyScreen()),
    ('settings-data', const SettingsDataScreen()),
    ('settings-app', const SettingsAppScreen()),
  ]) {
    screenshot(name, (tester) => _settings(tester, _personal, screen: screen));
  }
}
