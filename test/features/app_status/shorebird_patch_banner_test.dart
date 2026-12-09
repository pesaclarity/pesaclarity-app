// tool/prepare_foss.sh deletes this test with the Shorebird banner.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/config/flavor.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/features/app_status/application/automatic_updates.dart';
import 'package:pesaclarity/src/features/app_status/presentation/shorebird_patch_banner.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import 'app_status_fakes.dart';

class _FakeUpdater implements ShorebirdUpdater {
  _FakeUpdater(this.status, {this.fails = false});

  UpdateStatus status;
  bool fails;
  bool throwsOnCheck = false;
  var checks = 0;
  var updates = 0;
  Completer<void>? gate;

  @override
  bool get isAvailable => true;

  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async {
    checks++;
    if (throwsOnCheck) throw Exception('offline');
    return status;
  }

  @override
  Future<void> update({UpdateTrack? track}) async {
    updates++;
    await gate?.future;
    if (fails) throw Exception('offline');
    status = UpdateStatus.restartRequired;
  }

  @override
  Future<Patch?> readCurrentPatch() async => null;

  @override
  Future<Patch?> readNextPatch() async => null;
}

void main() {
  late MemorySettings settings;
  late int restarts;

  setUp(() {
    settings = MemorySettings();
    restarts = 0;
  });

  Future<void> pump(
    WidgetTester tester,
    _FakeUpdater updater, {
    bool? automatic,
    AppFlavor flavor = AppFlavor.play,
    bool shorebird = true,
  }) async {
    if (automatic != null) {
      settings.values[AutomaticUpdatesController.settingsKey] = {
        'value': automatic,
      };
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appFlavorProvider.overrideWithValue(flavor),
          shorebirdBuiltProvider.overrideWithValue(shorebird),
          shorebirdUpdaterProvider.overrideWithValue(updater),
          mainSettingsRepositoryProvider.overrideWithValue(settings),
          clockProvider.overrideWithValue(() => testNow),
          appColdRestartProvider.overrideWithValue(() async => restarts++),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: ShorebirdPatchBanner()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('does nothing when not built with Shorebird', (tester) async {
    final updater = _FakeUpdater(UpdateStatus.outdated);
    await pump(tester, updater, shorebird: false);
    expect(updater.checks, 0);
  });

  testWidgets('does nothing in the foss flavor', (tester) async {
    final updater = _FakeUpdater(UpdateStatus.outdated);
    await pump(tester, updater, flavor: AppFlavor.foss);
    expect(updater.checks, 0);
  });

  testWidgets('automatic is on by default: downloads silently, then offers '
      'Restart', (tester) async {
    final updater = _FakeUpdater(UpdateStatus.outdated)..gate = Completer();
    await pump(tester, updater);
    expect(updater.updates, 1);
    expect(find.text('Update available'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);

    updater.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Update downloaded.'), findsOneWidget);
    // Still up after the usual few seconds, so there is time to act.
    await tester.pump(const Duration(seconds: 8));
    expect(find.text('Update downloaded.'), findsOneWidget);
    await tester.tap(find.text('Restart'));
    await tester.pumpAndSettle();
    expect(restarts, 1);
  });

  testWidgets('automatic off: asks; No thanks closes and does not ask again '
      'on resume', (tester) async {
    final updater = _FakeUpdater(UpdateStatus.outdated);
    await pump(tester, updater, automatic: false);
    expect(find.text('Update available'), findsOneWidget);
    expect(find.text('Pesa Clarity'), findsOneWidget);
    expect(find.text('Pesa Clarity'), findsOneWidget);

    await tester.tap(find.text('No thanks'));
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsNothing);
    expect(updater.updates, 0);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(updater.checks, 2);
    expect(find.text('Update available'), findsNothing);
  });

  testWidgets('automatic off: Update says it is downloading, then offers '
      'Restart', (tester) async {
    final updater = _FakeUpdater(UpdateStatus.outdated)..gate = Completer();
    await pump(tester, updater, automatic: false);
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsNothing);
    expect(find.text('Downloading the update.'), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing);

    updater.gate!.complete();
    await tester.pumpAndSettle();
    expect(updater.updates, 1);
    expect(find.text('Update downloaded.'), findsOneWidget);
    expect(find.text('Restart'), findsOneWidget);
  });

  testWidgets('already downloaded: offers Restart', (tester) async {
    final updater = _FakeUpdater(UpdateStatus.restartRequired);
    await pump(tester, updater);
    expect(updater.updates, 0);
    expect(find.text('Update downloaded.'), findsOneWidget);
    await tester.tap(find.text('Restart'));
    await tester.pumpAndSettle();
    expect(restarts, 1);
  });

  testWidgets('a failed download says so and can be tried again', (
    tester,
  ) async {
    final updater = _FakeUpdater(UpdateStatus.outdated, fails: true);
    await pump(tester, updater);
    expect(find.text('The update could not be downloaded.'), findsOneWidget);

    updater.fails = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(updater.updates, 2);
    expect(find.text('Update downloaded.'), findsOneWidget);
  });

  testWidgets('says nothing when the check fails offline', (tester) async {
    final updater = _FakeUpdater(UpdateStatus.outdated)..throwsOnCheck = true;
    await pump(tester, updater);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Update available'), findsNothing);
  });

  testWidgets('says nothing when up to date', (tester) async {
    final updater = _FakeUpdater(UpdateStatus.upToDate);
    await pump(tester, updater);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a resume during a download does not start another', (
    tester,
  ) async {
    final updater = _FakeUpdater(UpdateStatus.outdated)..gate = Completer();
    await pump(tester, updater);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(updater.updates, 1);
    updater.gate!.complete();
    await tester.pumpAndSettle();
  });
}
