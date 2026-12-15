import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/connection.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/database/pre_upgrade_copy.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../domain/storage/storage_rules.dart';
import '../../ask/model/ask_model_controller.dart';
import '../../backup/application/backup_providers.dart';
import '../data/storage_scanner.dart';

export '../../../domain/storage/storage_rules.dart';

/// What Profile › Storage shows.
class StorageView {
  const StorageView({
    required this.items,
    required this.documentsBytes,
    required this.documentsCount,
    required this.freeBytes,
    required this.copyFlagged,
    required this.copyStarts,
  });

  final List<StorageItem> items;
  final int documentsBytes;
  final int documentsCount;
  final int? freeBytes;

  /// A check after the last upgrade found something: removing the copy
  /// asks first.
  final bool copyFlagged;

  /// Clean starts counted so far for the pre-update copy, of 3.
  final int copyStarts;

  Iterable<StorageItem> of(StorageKind kind) =>
      items.where((i) => i.kind == kind);

  int bytesOf(StorageKind kind) =>
      kind == StorageKind.documents ? documentsBytes : totalBytes(of(kind));

  int get usedBytes =>
      totalBytes(items.where((i) => i.kind != StorageKind.documents)) +
      documentsBytes;
}

final storageScannerProvider = FutureProvider<StorageScanner>(
  (ref) async => StorageScanner(
    support: await getApplicationSupportDirectory(),
    temp: await getTemporaryDirectory(),
  ),
);

final storageProvider = FutureProvider<StorageView>((ref) async {
  final scanner = await ref.watch(storageScannerProvider.future);
  final db = ref.watch(appDatabaseProvider);
  final docs = await db
      .customSelect(
        'SELECT count(*) AS n, coalesce(sum(length(bytes)), 0) AS b '
        'FROM document_files',
      )
      .getSingle();
  final copy = PreUpgradeCopy(
    await databaseFile(ref.read(activeSpaceIdProvider)),
  );
  final about = copy.about;
  return StorageView(
    items: await scanner.scan(),
    documentsBytes: docs.read<int>('b'),
    documentsCount: docs.read<int>('n'),
    freeBytes: await ref.read(phoneFreeBytesProvider)(),
    copyFlagged:
        ref.watch(upgradeStatusProvider).flagged || about?['keep'] == true,
    copyStarts: (about?['starts'] as int?) ?? 0,
  );
});

/// Clear cache by itself over 200 MB; on unless the person turned it off.
final autoClearCacheProvider = FutureProvider<bool>((ref) async {
  final json = await ref
      .watch(mainSettingsRepositoryProvider)
      .readJson(StorageActions.autoClearKey);
  return json?['on'] != false;
});

/// What the Storage screen does.
class StorageActions {
  StorageActions(this._ref);

  final Ref _ref;
  static const autoClearKey = 'storage.autoClear';

  /// Clears the cache, and old exports with [oldExports]. Returns bytes.
  Future<int> clearCache({bool oldExports = false}) async {
    final scanner = await _ref.read(storageScannerProvider.future);
    final freed = await scanner.clear(
      clearPlan(
        await scanner.scan(),
        now: _ref.read(clockProvider)(),
        oldExports: oldExports,
      ),
    );
    _ref.invalidate(storageProvider);
    return freed;
  }

  /// Clears the cache when it passes 200 MB and the person allows it.
  Future<int> autoClearIfDue() async {
    if (!await _ref.read(autoClearCacheProvider.future)) return 0;
    final scanner = await _ref.read(storageScannerProvider.future);
    final cache = (await scanner.scan()).where(
      (i) => i.kind == StorageKind.cache,
    );
    if (!shouldAutoClear(cacheBytes: totalBytes(cache), enabled: true)) {
      return 0;
    }
    return scanner.clear(clearPlan(cache, now: _ref.read(clockProvider)()));
  }

  Future<void> setAutoClear(bool on) async {
    await _ref.read(mainSettingsRepositoryProvider).writeJson(autoClearKey, {
      'on': on,
    });
    _ref.invalidate(autoClearCacheProvider);
  }

  /// Removes the open space's pre-update copy.
  Future<void> removePreUpdateCopy() async {
    await PreUpgradeCopy(await databaseFile(_ref.read(activeSpaceIdProvider)))
        .discard();
    _ref.invalidate(storageProvider);
  }

  /// Removes the Ask model at [item]; Ask answers without it after.
  Future<void> removeModel(StorageItem item) async {
    final installed = _ref.read(askModelControllerProvider).installed;
    if (installed != null) {
      await _ref.read(askModelControllerProvider.notifier).deleteModel();
    }
    final path = item.path;
    if (path != null && File(path).existsSync()) await File(path).delete();
    _ref.invalidate(storageProvider);
  }
}

final storageActionsProvider = Provider<StorageActions>(StorageActions.new);
