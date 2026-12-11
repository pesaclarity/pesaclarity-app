import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import '../../../shared/widgets/states.dart';
import '../application/automatic_updates.dart';
import 'update_available_sheet.dart';

/// Shorebird's updater; tests replace it. tool/prepare_foss.sh swaps this
/// file for tool/foss/shorebird_patch_banner.dart, so the foss build has no
/// Shorebird package at all.
final shorebirdUpdaterProvider = Provider<ShorebirdUpdater>(
  (ref) => ShorebirdUpdater(),
);

/// What this run of the app has done about patches, so Home coming and
/// going does not check, ask or download twice.
class PatchSession {
  var checking = false;
  var downloading = false;
  var asked = false;
  var readyNoted = false;
}

final patchSessionProvider = Provider<PatchSession>((ref) => PatchSession());

/// Checks for a code push patch on launch and on resume, in play builds
/// made with PESACLARITY_SHOREBIRD=true. With "Update automatically" on it
/// downloads by itself; off, it asks once a run. Says what happened in a
/// note at the bottom; draws nothing itself. Mounted on Home, under the
/// app's ScaffoldMessenger and Navigator.
class ShorebirdPatchBanner extends ConsumerWidget {
  const ShorebirdPatchBanner({this.enabled, super.key});

  /// Whether code push runs; the build's own answer when null.
  final bool? enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!(enabled ?? ref.watch(codePushActiveProvider))) {
      return const SizedBox.shrink();
    }
    return const _PatchWatcher();
  }
}

class _PatchWatcher extends ConsumerStatefulWidget {
  const _PatchWatcher();

  @override
  ConsumerState<_PatchWatcher> createState() => _PatchWatcherState();
}

class _PatchWatcherState extends ConsumerState<_PatchWatcher> {
  late final AppLifecycleListener _lifecycle;

  PatchSession get _session => ref.read(patchSessionProvider);
  ShorebirdUpdater get _updater => ref.read(shorebirdUpdaterProvider);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(_check()));
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_check()));
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    final session = _session;
    if (!mounted || session.checking || session.downloading) return;
    if (!_updater.isAvailable) return;
    session.checking = true;
    try {
      final UpdateStatus status;
      try {
        status = await _updater.checkForUpdate();
      } catch (_) {
        return; // Offline, or no release: say nothing.
      }
      if (!mounted) return;
      switch (status) {
        case UpdateStatus.restartRequired:
          _noteReady();
        case UpdateStatus.outdated:
          final automatic = await ref.read(automaticUpdatesProvider.future);
          if (!mounted) return;
          if (automatic) {
            unawaited(_download());
          } else if (!session.asked) {
            session.asked = true;
            unawaited(_ask());
          }
        case _:
          break;
      }
    } finally {
      session.checking = false;
    }
  }

  Future<void> _ask() async {
    final messenger = ScaffoldMessenger.of(context);
    final yes = await showUpdateAvailableSheet(context);
    if (yes != true || !mounted) return;
    showNoteOn(messenger, 'Downloading the update.');
    await _download();
  }

  Future<void> _download() async {
    if (!mounted) return;
    final session = _session;
    if (session.downloading) return;
    session.downloading = true;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _updater.update();
      session.readyNoted = false;
      _noteReady(messenger);
    } catch (_) {
      showNoteOn(
        messenger,
        'The update could not be downloaded.',
        action: 'Try again',
        onAction: () => unawaited(_download()),
      );
    } finally {
      session.downloading = false;
    }
  }

  void _noteReady([ScaffoldMessengerState? on]) {
    final session = _session;
    if (session.readyNoted) return;
    final messenger = on ?? ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    session.readyNoted = true;
    final restart = ref.read(appColdRestartProvider);
    showNoteOn(
      messenger,
      'Update downloaded.',
      action: 'Restart',
      onAction: () => unawaited(restart()),
      actionFor: const Duration(seconds: 12),
    );
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
