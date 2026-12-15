import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/connection.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/database/pre_upgrade_copy.dart';
import '../../../domain/spaces/space.dart';
import '../../backup/application/backup_providers.dart';
import '../../backup/application/backup_service.dart';
import '../../backup/data/local_database_backup.dart';
import '../../backup/data/raw_file_data_store.dart';

export '../../../domain/backup/upgrade_failure.dart';

/// What Export backup came to.
enum UpgradeExport { shared, notSetUp, failed }

/// What the screen for an upgrade that could not finish, and Backup's
/// "Restore pre-update copy", do (docs/audit/17-upgrade-safety.md).
class UpgradeRecovery {
  UpgradeRecovery(this._ref);

  final Ref _ref;

  String get _space =>
      _ref.read(upgradeStatusProvider).spaceId ??
      _ref.read(activeSpaceIdProvider);

  Provider<AppDatabase> _provider(String space) =>
      space == personalSpaceId ? personalDatabaseProvider : appDatabaseProvider;

  /// The person has seen the notice after an upgrade's checks.
  void seen() => _ref.read(upgradeStatusProvider.notifier).seen();

  /// Opens the data again, which runs the upgrade again from the start.
  void tryAgain() {
    final space = _space;
    _ref.read(upgradeStatusProvider.notifier).retrying();
    _ref.invalidate(_provider(space));
  }

  /// Whether the open space has a copy from before its last upgrade.
  Future<bool> hasCopy([String? space]) async =>
      PreUpgradeCopy(await databaseFile(space ?? _space)).exists;

  /// Puts the copy taken before the upgrade back in place of the data, and
  /// removes it. The app then opens it, upgrading it again.
  Future<void> restoreCopy() async {
    final space = _space;
    final live = await databaseFile(space);
    final copy = PreUpgradeCopy(live);
    if (!copy.exists) throw StateError('No pre-update copy');
    final lock = _ref.read(databaseFileLockProvider);
    final provider = _provider(space);
    final current = _ref.read(provider);
    final release = lock.hold();
    try {
      _ref.invalidate(provider);
      await lock.close(current);
      final staged = File('${live.path}.restoring');
      await copy.file.copy(staged.path);
      await swapDatabaseFiles(live: live, staged: staged);
      await copy.discard();
    } finally {
      release();
    }
    _ref.read(upgradeStatusProvider.notifier).retrying();
  }

  /// Shares an encrypted backup of the data as it lies on the phone, at
  /// its old version, without opening it.
  Future<UpgradeExport> exportBackup() async {
    final space = _space;
    try {
      final service = BackupService(
        data: RawFileDataStore(
          openSpace: space,
          file: await databaseFile(space),
          keyHex: await _ref.read(databaseKeyStoreProvider).readOrCreateKey(),
        ),
        settings: _ref.read(backupSettingsRepositoryProvider),
        workDirectory: () async =>
            Directory(p.join((await getTemporaryDirectory()).path, 'backup')),
        clock: _ref.read(clockProvider),
        kdfParams: _ref.read(backupKdfParamsProvider),
      );
      final file = await service.createShareCopy();
      await _ref
          .read(fileSharerProvider)
          .shareFile(
            file,
            subject: 'Pesa Clarity backup',
            text:
                'Encrypted Pesa Clarity backup. It opens with your '
                'passphrase or recovery key.',
          );
      return UpgradeExport.shared;
    } on BackupNotSetUpException {
      return UpgradeExport.notSetUp;
    } on Object {
      return UpgradeExport.failed;
    }
  }

  /// Shares [failure]'s report, which the person has read first: versions,
  /// step and error type only.
  Future<void> sendReport(UpgradeFailure failure) => _share(failure.report);

  Future<void> _share(String text) => _ref
      .read(fileSharerProvider)
      .shareText(text, subject: 'Pesa Clarity upgrade report');
}

extension UpgradeCheckReport on UpgradeRecovery {
  /// Shares what a check after an upgrade found: names, never amounts.
  Future<void> sendCheckReport(List<String> differences) => _share(
    'Pesa Clarity upgrade check\n'
    'Schema version of the app: ${AppDatabase.latestSchemaVersion}\n'
    'Differences: ${differences.join(', ')}\n',
  );
}

final upgradeRecoveryProvider = Provider<UpgradeRecovery>(UpgradeRecovery.new);

/// How the last opening of the data went, for the screens.
final upgradeStateProvider = Provider<UpgradeState>(
  (ref) => ref.watch(upgradeStatusProvider),
);

/// Whether the open space keeps a copy from before its last upgrade.
final preUpdateCopyProvider = FutureProvider<bool>((ref) {
  ref.watch(appDatabaseProvider);
  return ref.read(upgradeRecoveryProvider).hasCopy();
});
