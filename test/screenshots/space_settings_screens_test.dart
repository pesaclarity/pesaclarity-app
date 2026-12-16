// Mockup 03 (Space settings by kind), approved, with synthetic spaces, for
// the accessibility check and docs/audit/screenshots.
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
      child: shotApp(const ProfileScreen()),
    ),
  );
  await settleFrames(tester);
  // From the space's own section down, as the mockup shows it.
  await tester.scrollUntilVisible(
    find.byKey(const Key('profile-categories')),
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.drag(find.byType(Scrollable).first, const Offset(0, 160));
  await settleFrames(tester);
  await snap(tester);
}

void main() {
  screenshot(
    'settings-personal',
    (tester) => _settings(
      tester,
      const Space(id: 'w1', name: 'Wanjiku personal', kind: SpaceKind.personal),
    ),
  );
  screenshot(
    'settings-consulting',
    (tester) => _settings(
      tester,
      const Space(id: 'k1', name: 'Kamau Advisory', kind: SpaceKind.business),
      sells: BusinessSells.services,
    ),
  );
  screenshot(
    'settings-retail',
    (tester) => _settings(
      tester,
      const Space(id: 'm1', name: 'Mama Mboga stall', kind: SpaceKind.business),
      sells: BusinessSells.products,
    ),
  );
}
