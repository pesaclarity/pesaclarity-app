import 'package:drift/drift.dart';

import 'app_database.dart';
import 'pre_upgrade_copy.dart';

/// Why an upgrade did not finish, with nothing of the person's data in it:
/// the versions, the step and the kind of error only.
class UpgradeFailure {
  const UpgradeFailure({
    required this.from,
    required this.to,
    required this.step,
    required this.errorType,
  });

  final int from;
  final int to;

  /// The version the failing step was bringing the file to.
  final int step;

  /// The error's type from a fixed list, never its message.
  final String errorType;

  static const errorTypes = [
    'SqliteException',
    'StateError',
    'ArgumentError',
    'TypeError',
    'FormatException',
    'FileSystemException',
  ];

  static String typeOf(Object error) {
    final name = error.runtimeType.toString();
    return errorTypes.firstWhere(name.startsWith, orElse: () => 'Other');
  }

  /// The diagnostic report, as the person sees it before sharing it.
  String get report =>
      'Pesa Clarity upgrade report\n'
      'Schema version on the phone: $from\n'
      'Schema version of the app: $to\n'
      'Step that failed: $step\n'
      'Error type: $errorType\n';
}

/// Watches one database's upgrade (docs/audit/17-upgrade-safety.md): keeps
/// the copy taken before it ([copy]), notes a failure, and counts clean
/// starts so the copy goes in time.
class UpgradeGuard {
  UpgradeGuard({this.onFailure, this.onOpened});

  /// Set by the opener once it knows the file.
  PreUpgradeCopy? copy;

  final void Function(UpgradeFailure failure)? onFailure;

  /// After a clean open: whether it followed an upgrade.
  final void Function({required bool upgraded})? onOpened;

  UpgradeFailure? failure;

  /// Runs before the first upgrade step.
  Future<void> beforeUpgrade(AppDatabase db, int from, int to) async {}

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
      errorType: UpgradeFailure.typeOf(error),
    );
    onFailure?.call(f);
  }

  /// The database opened cleanly at [details]'s version.
  Future<void> opened(AppDatabase db, OpeningDetails details) async {
    failure = null;
    await copy?.openedCleanly(details.versionNow, keep: keepCopy);
    onOpened?.call(upgraded: details.hadUpgrade);
  }

  /// Whether the copy must stay whatever the starts (a check found
  /// something).
  bool keepCopy = false;
}
