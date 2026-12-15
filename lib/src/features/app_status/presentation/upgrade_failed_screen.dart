import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/upgrade_recovery.dart';

/// Covers the app when an upgrade of its data could not finish: the data
/// is as it was, and the person can try again, take a backup, put back the
/// copy from before the update or send a report.
class UpgradeFailedGate extends ConsumerWidget {
  const UpgradeFailedGate({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(upgradeStateProvider);
    final failure = status.failure;
    if (failure != null) return UpgradeFailedScreen(failure: failure);
    if (!status.flagged) return child;
    // A check after the upgrade found a difference: say so above the app.
    return Column(
      children: [
        Material(
          child: SafeArea(
            bottom: false,
            child: UpgradeCheckNotice(differences: status.differences),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: child,
          ),
        ),
      ],
    );
  }
}

/// Says a check after the update found a difference, keeps the copy from
/// before it, and offers the report (names only, no amounts).
class UpgradeCheckNotice extends ConsumerWidget {
  const UpgradeCheckNotice({required this.differences, super.key});

  final List<String> differences;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.fromLTRB(Layout.gutter, 8, Layout.gutter, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Notice(
          'After the update, a check found something to look at. The copy '
          'from before the update is kept: you can restore it in Backup.',
          tone: Tone.warning,
        ),
        const SizedBox(height: 8),
        ButtonPair(
          primary: FilledButton(
            key: const Key('upgrade-check-ok'),
            onPressed: () => ref.read(upgradeRecoveryProvider).seen(),
            child: const Text('OK'),
          ),
          secondary: OutlinedButton(
            key: const Key('upgrade-check-report'),
            onPressed: () =>
                ref.read(upgradeRecoveryProvider).sendCheckReport(differences),
            child: const Text('Send report'),
          ),
        ),
      ],
    ),
  );
}

class UpgradeFailedScreen extends ConsumerStatefulWidget {
  const UpgradeFailedScreen({required this.failure, super.key});

  final UpgradeFailure failure;

  @override
  ConsumerState<UpgradeFailedScreen> createState() =>
      _UpgradeFailedScreenState();
}

class _UpgradeFailedScreenState extends ConsumerState<UpgradeFailedScreen> {
  bool _busy = false;
  bool? _hasCopy;

  UpgradeRecovery get _recovery => ref.read(upgradeRecoveryProvider);

  @override
  void initState() {
    super.initState();
    _recovery.hasCopy().then(
      (has) => mounted ? setState(() => _hasCopy = has) : null,
      onError: (Object _) => mounted ? setState(() => _hasCopy = false) : null,
    );
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() => _busy = true);
    try {
      await work();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() => _run(() async {
    final outcome = await _recovery.exportBackup();
    if (!mounted) return;
    switch (outcome) {
      case UpgradeExport.shared:
        break;
      case UpgradeExport.notSetUp:
        showNote(
          context,
          'Backups are not set up on this phone yet, so there is nothing to '
          'export with. Your data is unchanged.',
        );
      case UpgradeExport.failed:
        showNote(context, 'The backup could not be made.', problem: true);
    }
  });

  Future<void> _restore() async {
    final yes = await confirmDelete(
      context,
      title: 'Restore the pre-update copy?',
      body:
          'Your data goes back to the copy kept just before this update. '
          'The app then tries the update again.',
      action: 'Restore',
    );
    if (!yes || !mounted) return;
    await _run(() async {
      try {
        await _recovery.restoreCopy();
      } on Object {
        if (mounted) {
          showNote(context, 'The copy could not be restored.', problem: true);
        }
      }
    });
  }

  Future<void> _report() async {
    final send = await showAdaptiveDialog<bool>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        scrollable: true,
        title: const Text('Send a report?'),
        content: Text(
          'Only this goes, nothing of your money or messages:\n\n'
          '${widget.failure.report}',
        ),
        actions: [
          DialogAction(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Not now'),
          ),
          DialogAction(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    if (send ?? false) await _recovery.sendReport(widget.failure);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return PopScope(
      canPop: false,
      child: Scaffold(
        key: const Key('upgrade-failed'),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(Layout.gutter),
            children: [
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppMark(),
              ),
              const SizedBox(height: 48),
              Semantics(
                header: true,
                child: Text(
                  "The update couldn't finish",
                  style: theme.textTheme.headlineLarge,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Your data is unchanged. Nothing was lost: the app put '
                'everything back as it was before the update.',
                style: theme.textTheme.bodyLarge!.copyWith(
                  color: colors.textMuted,
                ),
              ),
              if (widget.failure.isStorageFull) ...[
                const SizedBox(height: 12),
                Text(
                  'Your phone is out of storage. Free up some space, then '
                  'tap Try again.',
                  key: const Key('upgrade-storage-full'),
                  style: theme.textTheme.bodyLarge,
                ),
              ],
              const SizedBox(height: 32),
              FilledButton(
                key: const Key('upgrade-try-again'),
                onPressed: _busy ? null : _recovery.tryAgain,
                child: const Text('Try again'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('upgrade-export'),
                onPressed: _busy ? null : _export,
                child: const Text('Export backup'),
              ),
              if (_hasCopy ?? false) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  key: const Key('upgrade-restore'),
                  onPressed: _busy ? null : _restore,
                  child: const Text('Restore pre-update copy'),
                ),
              ],
              const SizedBox(height: 12),
              TextButton(
                key: const Key('upgrade-report'),
                onPressed: _busy ? null : _report,
                child: const Text('Send diagnostic report'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
