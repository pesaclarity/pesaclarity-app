// The screen shown when an upgrade of the data could not finish
// (docs/audit/17-upgrade-safety.md).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/app_status/application/upgrade_recovery.dart';
import 'package:pesaclarity/src/features/app_status/presentation/upgrade_failed_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

const failure = UpgradeFailure(
  from: 70,
  to: 79,
  step: 74,
  errorType: 'SqliteException',
);

class FakeRecovery implements UpgradeRecovery {
  FakeRecovery({this.copy = true});

  final bool copy;
  final calls = <String>[];

  @override
  void tryAgain() => calls.add('try');

  @override
  void seen() => calls.add('seen');

  @override
  Future<bool> hasCopy([String? space]) async => copy;

  @override
  Future<void> restoreCopy() async => calls.add('restore');

  @override
  Future<UpgradeExport> exportBackup() async {
    calls.add('export');
    return UpgradeExport.notSetUp;
  }

  @override
  Future<void> sendReport(UpgradeFailure f) async => calls.add('report');
}

Widget app(FakeRecovery recovery) => ProviderScope(
  overrides: [upgradeRecoveryProvider.overrideWithValue(recovery)],
  child: MaterialApp(
    theme: AppTheme.light,
    home: const UpgradeFailedScreen(failure: failure),
  ),
);

void main() {
  testWidgets('says the data is unchanged and offers every way out', (
    tester,
  ) async {
    final recovery = FakeRecovery();
    await tester.pumpWidget(app(recovery));
    await tester.pumpAndSettle();
    expect(find.text("The update couldn't finish"), findsOneWidget);
    expect(find.textContaining('Your data is unchanged'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    expect(recovery.calls, ['try']);

    await tester.tap(find.text('Export backup'));
    await tester.pumpAndSettle();
    expect(recovery.calls.last, 'export');
    expect(find.textContaining('Backups are not set up'), findsOneWidget);

    await tester.ensureVisible(find.text('Restore pre-update copy'));
    await tester.tap(find.text('Restore pre-update copy'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore'));
    await tester.pumpAndSettle();
    expect(recovery.calls.last, 'restore');
  });

  testWidgets('the report is shown before it is sent, and only if chosen', (
    tester,
  ) async {
    final recovery = FakeRecovery(copy: false);
    await tester.pumpWidget(app(recovery));
    await tester.pumpAndSettle();
    expect(find.text('Restore pre-update copy'), findsNothing);
    await tester.ensureVisible(find.text('Send diagnostic report'));
    await tester.tap(find.text('Send diagnostic report'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Step that failed: 74'), findsOneWidget);
    expect(find.textContaining('Error type: SqliteException'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(recovery.calls, isEmpty);
    await tester.tap(find.text('Send diagnostic report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(recovery.calls, ['report']);
  });

  testWidgets('the gate covers the app only while an upgrade failed', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [upgradeRecoveryProvider.overrideWithValue(FakeRecovery())],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const UpgradeFailedGate(child: Text('The app')),
        ),
      ),
    );
    expect(find.text('The app'), findsOneWidget);
    container.read(upgradeStatusProvider.notifier).failed('personal', failure);
    await tester.pumpAndSettle();
    expect(find.text("The update couldn't finish"), findsOneWidget);
    container.read(upgradeStatusProvider.notifier).retrying();
    await tester.pumpAndSettle();
    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('a difference after an upgrade is said above the app', (
    tester,
  ) async {
    final recovery = FakeRecovery();
    final container = ProviderContainer(
      overrides: [upgradeRecoveryProvider.overrideWithValue(recovery)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const UpgradeFailedGate(child: Text('The app')),
        ),
      ),
    );
    container.read(upgradeStatusProvider.notifier).differed('personal', [
      'rows in transactions',
    ]);
    await tester.pumpAndSettle();
    expect(find.textContaining('a check found something'), findsOneWidget);
    expect(find.text('The app'), findsOneWidget);
    await tester.tap(find.text('OK'));
    expect(recovery.calls, ['seen']);
    container.read(upgradeStatusProvider.notifier).seen();
    await tester.pumpAndSettle();
    expect(find.textContaining('a check found something'), findsNothing);
  });
}
