import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:sqlite3/common.dart' show SqliteException;

import '../../domain/backup/upgrade_failure.dart';
import 'app_database.dart';
import 'pre_upgrade_copy.dart';
import 'upgrade_checks.dart';

export '../../domain/backup/upgrade_failure.dart';

/// Watches one database's upgrade (docs/audit/17-upgrade-safety.md): keeps
/// the copy taken before it ([copy]), notes a failure, and counts clean
/// starts so the copy goes in time.
class UpgradeGuard {
  UpgradeGuard({this.onFailure, this.onOpened, this.onDifferences});

  /// Set by the opener once it knows the file.
  PreUpgradeCopy? copy;

  final void Function(UpgradeFailure failure)? onFailure;

  /// After a clean open: whether it followed an upgrade.
  final void Function({required bool upgraded})? onOpened;

  /// A check after the upgrade found these differences (names only).
  final void Function(List<String> differences)? onDifferences;

  UpgradeFailure? failure;

  UpgradeFigures? _before;

  /// What the checks after the last upgrade found; empty when all held.
  List<String> differences = const [];

  /// Runs before the first upgrade step: reads the figures to compare.
  Future<void> beforeUpgrade(AppDatabase db, int from, int to) async {
    _before = await UpgradeFigures.read(db);
  }

  void failed({
    required int from,
    required int to,
    required int step,
    required Object error,
  }) {
    final f = failure = UpgradeFailure(
      from: from,
      to: to,
      step: step,
      errorType: upgradeErrorType(error),
    );
    onFailure?.call(f);
  }

  /// The database opened cleanly at [details]'s version.
  Future<void> opened(AppDatabase db, OpeningDetails details) async {
    failure = null;
    final before = _before;
    if (details.hadUpgrade && before != null) {
      _before = null;
      differences = before.differences(await UpgradeFigures.read(db));
      if (differences.isNotEmpty) {
        keepCopy = true;
        onDifferences?.call(differences);
      }
    }
    await copy?.openedCleanly(details.versionNow, keep: keepCopy);
    onOpened?.call(upgraded: details.hadUpgrade);
  }

  /// Called as each upgrade step starts, inside the upgrade's transaction,
  /// with the version the step brings the file to. Does nothing here; tests
  /// override it to fail a step or to take the file as a killed process
  /// would leave it.
  void atStep(int step) {}

  /// Whether the copy must stay whatever the starts (a check found
  /// something).
  bool keepCopy = false;
}

/// The kind of [error] for the report, from [UpgradeFailure.errorTypes].
/// An error from the background isolate is judged by its cause, and a full
/// disk is named as such. SQLite may roll a transaction back by itself on a
/// full disk, so the rollback that follows fails: the error that caused it
/// is the one named.
String upgradeErrorType(Object error) {
  var e = error;
  while (true) {
    if (e is DriftRemoteException) {
      e = e.remoteCause;
    } else if (e is CouldNotRollBackException) {
      e = e.cause;
    } else {
      break;
    }
  }
  const sqliteFull = 13, noSpace = 28; // SQLITE_FULL, ENOSPC
  if ((e is SqliteException && e.resultCode == sqliteFull) ||
      (e is FileSystemException && e.osError?.errorCode == noSpace)) {
    return UpgradeFailure.storageFull;
  }
  return UpgradeFailure.typeOf(e);
}
