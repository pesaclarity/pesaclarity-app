// Profile › Storage (mockup 19) with made-up sizes, for the accessibility
// check (tool/accessibility.sh). Not marketing screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/features/storage/presentation/storage_screen.dart';

import '../features/storage/storage_screen_test.dart'
    show FakeActions, overrides, sampleView;
import 'harness.dart';

void main() {
  if (!checkAccessibility) return;
  screenshot('storage', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides(sampleView(free: 900000000), FakeActions()),
        child: shotApp(const StorageScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await snap(tester);
    await tester.ensureVisible(find.text('Clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    await snap(tester, variant: 'storage-clear');
  });
}
