import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/backup/backup_entry.dart';
import '../../../domain/backup/backup_settings.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/semantic_ids.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../../app_status/application/upgrade_recovery.dart';
import '../application/backup_labels.dart';
import '../application/backup_providers.dart';
import '../application/backup_service.dart';
import 'restore_flow.dart';

/// Backup and restore, under Profile.
class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});

  @override
  ConsumerState<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends ConsumerState<BackupScreen> {
  bool _busy = false;

  BackupController get _controller =>
      ref.read(backupControllerProvider.notifier);

  Future<bool> _ensureSetUp(BackupSettings settings) async {
    if (settings.isSetUp) return true;
    final done = await context.push<bool>(AppRoutes.backupSetup);
    return done ?? false;
  }

  Future<void> _toggle(
    BackupSettings settings,
    BackupLocationId id,
    bool on,
  ) async {
    if (on && !await _ensureSetUp(settings)) return;
    await _controller.setEnabled(id, on);
  }

  Future<void> _backUpNow(BackupSettings settings) async {
    if (!await _ensureSetUp(settings)) return;
    final active = _controller.activeLocations(
      await ref.read(backupControllerProvider.future),
      asked: true,
    );
    if (active.isEmpty) {
      _tell('Turn on a place to back up to, or use Share a copy.');
      return;
    }
    await _run('Backing up', () async {
      _tell(backupRunMessage(await _controller.backUpNow()));
    });
  }

  Future<void> _share(BackupSettings settings) async {
    if (!await _ensureSetUp(settings)) return;
    await _run('Preparing a copy', () async {
      final file = await ref.read(backupServiceProvider).createShareCopy();
      await ref
          .read(fileSharerProvider)
          .shareFile(
            file,
            subject: 'Pesa Clarity backup',
            text:
                'Encrypted Pesa Clarity backup. It opens with your '
                'passphrase or recovery key.',
          );
    });
  }

  Future<void> _restorePreUpdate() async {
    final yes = await confirmDelete(
      context,
      title: 'Restore the pre-update copy?',
      body:
          'Your data goes back to the copy kept just before the last update. '
          'Anything added since is replaced.',
      action: 'Restore',
    );
    if (!yes || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(upgradeRecoveryProvider).restoreCopy();
      ref.invalidate(preUpdateCopyProvider);
      _tell('The pre-update copy is back.');
    } on Object {
      _tell('The copy could not be restored.', problem: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _run(String label, Future<void> Function() work) async {
    setState(() => _busy = true);
    try {
      await work();
    } on BackupNotSetUpException {
      _tell('Set up backups first.');
    } on BackupLocationException catch (e) {
      // Being offline is no fault: trying again online works.
      _tell(e.message, problem: !e.offline);
    } on Exception {
      _tell('The backup stopped before it finished. Try again.', problem: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _tell(String message, {bool problem = false}) {
    if (mounted) showNote(context, message, problem: problem);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(backupControllerProvider);
    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          identifier: SemanticIds.titleBackup,
          child: const Text('Backup and restore'),
        ),
      ),
      body: switch (settings) {
        AsyncValue(value: final settings?) => _body(context, settings),
        // Failed, and perhaps trying again by itself meanwhile.
        AsyncValue(hasError: true) => ErrorView(
          'Backup settings could not load.',
          onRetry: () => ref.invalidate(backupControllerProvider),
        ),
        _ => const LoadingView(),
      },
    );
  }

  Widget _body(BuildContext context, BackupSettings settings) {
    final availability = ref.watch(backupAvailabilityProvider);
    final driveAllowed = ref.watch(driveAllowedProvider);
    final now = ref.watch(clockProvider)();
    final enabled = settings.enabled;

    final folder = settings.folder;
    return LedgerPageList(
      lazy: false,
      top: 0,
      children: [
        _Status(settings: settings, now: now),
        if (_busy)
          const Padding(
            padding: EdgeInsets.fromLTRB(ledgerGutter, 16, ledgerGutter, 0),
            child: LinearProgressIndicator(),
          ),
        LedgerActions(
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : () => _backUpNow(settings),
              icon: const Icon(Icons.cloud_upload_outlined, size: 20),
              label: const Text('Back up now'),
            ),
            OutlinedButton(
              onPressed: _busy ? null : () => _share(settings),
              child: const Text('Share a copy'),
            ),
          ],
        ),
        ...ledgerGroup(title: 'Back up to', [
          _DestinationTile(
            key: const Key('backup-vault'),
            icon: Icons.lock_outline,
            title: BackupLocationId.vault.label,
            subtitle: !availability.vault
                ? 'Available when the vault service opens'
                : availability.signedIn
                ? 'Encrypted copies on the Pesa Clarity server'
                : 'Sign in from Profile to use it',
            value:
                availability.vaultReady &&
                enabled.contains(BackupLocationId.vault),
            onChanged: availability.vaultReady && !_busy
                ? (on) => _toggle(settings, BackupLocationId.vault, on)
                : null,
          ),
          if (driveAllowed)
            _DestinationTile(
              key: const Key('backup-drive'),
              icon: Icons.public,
              title: BackupLocationId.drive.label,
              subtitle: availability.drive
                  ? 'Your own account · '
                        '${enabled.contains(BackupLocationId.drive) ? 'connected' : 'not connected'}'
                  : 'Your own account · coming soon',
              value:
                  availability.drive &&
                  enabled.contains(BackupLocationId.drive),
              onChanged: availability.drive && !_busy
                  ? (on) => _toggle(settings, BackupLocationId.drive, on)
                  : null,
            ),
          _DestinationTile(
            key: const Key('backup-device'),
            icon: Icons.smartphone_outlined,
            title: BackupLocationId.deviceFolder.label,
            subtitle: folder == null
                ? '.pcbackup file in a folder you choose · offline'
                : '.pcbackup file in ${folder.name} · offline',
            value: enabled.contains(BackupLocationId.deviceFolder),
            onChanged: _busy
                ? null
                : (on) => _toggle(settings, BackupLocationId.deviceFolder, on),
          ),
        ]),
        ...ledgerGroup(
          title: 'Restore from',
          [
            _SourceTile(
              icon: Icons.lock_outline,
              title: 'Vault',
              trailing: !availability.vault
                  ? 'Coming soon'
                  : availability.signedIn
                  ? 'See backups'
                  : 'Sign in first',
              onTap: availability.vaultReady && !_busy
                  ? () => _restoreFrom(
                      settings,
                      BackupLocationId.vault,
                      'Vault backups',
                    )
                  : null,
            ),
            if (driveAllowed)
              _SourceTile(
                icon: Icons.public,
                title: 'Google Drive',
                trailing: availability.drive ? 'Sign in' : 'Coming soon',
                onTap: availability.drive && !_busy
                    ? () => _restoreFrom(
                        settings,
                        BackupLocationId.drive,
                        'Google Drive backups',
                      )
                    : null,
              ),
            // Kept just before the last update of the data, for a while.
            if (ref.watch(preUpdateCopyProvider).value ?? false)
              _SourceTile(
                key: const Key('backup-pre-update-copy'),
                icon: Icons.history,
                title: 'Restore pre-update copy',
                trailing: 'Restore',
                onTap: _busy ? null : _restorePreUpdate,
              ),
            if (folder != null)
              _SourceTile(
                icon: Icons.folder_outlined,
                title: folder.name,
                trailing: 'See backups',
                onTap: _busy
                    ? null
                    : () => _restoreFrom(
                        settings,
                        BackupLocationId.deviceFolder,
                        'Backups in ${folder.name}',
                      ),
              ),
            _SourceTile(
              icon: Icons.smartphone_outlined,
              title: 'A file on this phone',
              trailing: 'Choose file',
              onTap: _busy ? null : () => restoreFromPickedFile(context, ref),
            ),
          ],
          footer:
              'Restores need your passphrase or recovery key. Your current '
              'data stays until the restore succeeds.',
        ),
        if (settings.isSetUp || folder != null)
          ...ledgerGroup(title: 'Keys', [
            if (settings.isSetUp)
              ListTile(
                leading: const Icon(Icons.key_outlined),
                title: const Text('Change passphrase and recovery key'),
                trailing: const Icon(Icons.chevron_right),
                enabled: !_busy,
                onTap: () => context.push<bool>(AppRoutes.backupSetup),
              ),
            if (folder != null)
              ListTile(
                leading: const Icon(Icons.drive_folder_upload_outlined),
                title: const Text('Change backup folder'),
                trailing: const Icon(Icons.chevron_right),
                enabled: !_busy,
                onTap: _controller.changeFolder,
              ),
          ]),
      ],
    );
  }

  Future<void> _restoreFrom(
    BackupSettings settings,
    BackupLocationId id,
    String title,
  ) async {
    final location = _controller.locationFor(id, settings, asked: true);
    if (location == null) return;
    if (id == BackupLocationId.drive) {
      final auth = ref.read(driveAuthProvider);
      if (await auth.currentAccount() == null && await auth.signIn() == null) {
        return;
      }
    }
    if (!mounted) return;
    await restoreFromLocation(context, ref, location, title);
  }
}

/// The last backup as the screen's figure, with how copies are locked
/// under it, and Set up until backups are set up.
class _Status extends StatelessWidget {
  const _Status({required this.settings, required this.now});

  final BackupSettings settings;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final last = settings.lastSuccessAt;
    final where = [
      for (final id in BackupLocationId.values)
        if (settings.lastSuccessTo.contains(id)) id.shortLabel,
    ].join(' + ');
    final caption = switch ((settings.isSetUp, last)) {
      (_, DateTime()) => [
        if (where.isNotEmpty) where,
        'Encrypted with your passphrase before upload.',
      ].join(' · '),
      (true, null) =>
        'Ready to back up. Every copy is encrypted with your passphrase on '
            'this phone.',
      (false, null) =>
        'Set up encrypted backups. Choose a passphrase and save your '
            'recovery key to start.',
    };
    final label = last == null ? null : backupTimeLabel(last, now);
    return Column(
      key: const Key('backup-status'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerHero(
          label: 'Last backup',
          text: label == null
              ? 'Not yet'
              : label[0].toUpperCase() + label.substring(1),
          caption: caption,
        ),
        if (!settings.isSetUp)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: ledgerGutter - 12),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => context.push<bool>(AppRoutes.backupSetup),
                child: const Text('Set up'),
              ),
            ),
          ),
      ],
    );
  }
}

class _DestinationTile extends StatelessWidget {
  const _DestinationTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    return SwitchListTile.adaptive(
      value: value,
      onChanged: onChanged,
      secondary: Icon(icon),
      title: Text(
        title,
        style: Theme.of(context).textTheme.bodyMedium!
            .copyWith(fontWeight: FontWeight.w500),
      ),
      subtitle: Text(
        subtitle,
        style: Theme.of(context).textTheme.bodySmall!
            .copyWith(color: colors.textMuted),
      ),
    );
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    required this.icon,
    required this.title,
    required this.trailing,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return ListTile(
      leading: Icon(icon),
      title: Text(title, style: theme.textTheme.bodyMedium),
      // What a tap does, or why the row is off.
      trailing: onTap == null
          ? Text(
              trailing,
              style: theme.textTheme.bodySmall!.copyWith(
                color: colors.textMuted,
              ),
            )
          : TrailingLink(trailing),
      enabled: onTap != null,
      onTap: onTap,
    );
  }
}
