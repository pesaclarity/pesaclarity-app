// The screen shown when an upgrade of the data could not finish, for the
// accessibility check (tool/accessibility.sh): at every text size, in light
// and dark. Not marketing screenshots, so tool/screenshots.sh skips them.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pesaclarity/src/features/app_status/application/upgrade_recovery.dart';
import 'package:pesaclarity/src/features/app_status/presentation/upgrade_failed_screen.dart';

import '../features/app_status/upgrade_failed_screen_test.dart'
    show FakeRecovery, failure;
import 'harness.dart';

void main() {
  if (!checkAccessibility) return;
  screenshot('upgrade-failed', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [upgradeRecoveryProvider.overrideWithValue(FakeRecovery())],
        child: shotApp(const UpgradeFailedScreen(failure: failure)),
      ),
    );
    await tester.pumpAndSettle();
    await snap(tester);
  });
}
