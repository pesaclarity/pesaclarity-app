// Backup and restore, and the first step of setting it up.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/config/flavor.dart';
import 'package:pesaclarity/src/core/backup/backup.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/features/backup/application/backup_providers.dart';
import 'package:pesaclarity/src/features/backup/data/backup_settings_repository.dart';
import 'package:pesaclarity/src/features/backup/data/key_value_store.dart';
import 'package:pesaclarity/src/features/backup/presentation/backup_screen.dart';
import 'package:pesaclarity/src/features/backup/presentation/backup_setup_screen.dart';

import '../helpers/test_app.dart';
import 'harness.dart';

final _now = DateTime(2026, 10, 26, 18);

Future<MemoryKeyValueStore> _backedUp() async {
  final store = MemoryKeyValueStore();
  final repo = BackupSettingsRepository(store);
  await repo.writeSecrets(
    BackupSecrets(
      passphrase: 'John anapenda chai',
      recoveryKey: RecoveryKey.generate(),
    ),
  );
  await repo.save(
    (await repo.load()).copyWith(
      enabled: {BackupLocationId.deviceFolder},
      folder: const DeviceFolder(uri: 'content://x', name: 'Pesa Clarity'),
      lastSuccessAt: _now.subtract(const Duration(hours: 3)),
      lastSuccessTo: {BackupLocationId.deviceFolder},
    ),
  );
  return store;
}

void main() {
  screenshot('backup', (tester) async {
    final store = (await tester.runAsync(_backedUp))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appFlavorProvider.overrideWithValue(AppFlavor.foss),
          clockProvider.overrideWithValue(() => _now),
          backupKeyValueStoreProvider.overrideWithValue(store),
        ],
        child: shotApp(const BackupScreen()),
      ),
    );
    await settleFrames(tester);
    await snap(tester);
  });

  screenshot('backup-setup', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(() => _now),
          backupKeyValueStoreProvider.overrideWithValue(MemoryKeyValueStore()),
        ],
        child: shotApp(const BackupSetupScreen()),
      ),
    );
    await settleFrames(tester);
    await snap(tester);
  });
}
