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
    storageFull,
  ];

  /// The phone ran out of storage (SQLite's SQLITE_FULL, or no space left
  /// for a file); the screen says to free some and try again.
  static const storageFull = 'StorageFull';

  bool get isStorageFull => errorType == storageFull;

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

/// How the last opening of a database went, for the screen that shows an
/// upgrade that could not finish (docs/audit/17-upgrade-safety.md).
class UpgradeState {
  const UpgradeState({
    this.failure,
    this.spaceId,
    this.flagged = false,
    this.differences = const [],
  });

  /// The upgrade that failed; null when none did.
  final UpgradeFailure? failure;

  /// The space whose database it was.
  final String? spaceId;

  /// A check after an upgrade found a difference: the copy is kept.
  final bool flagged;

  /// What differed, named without amounts, for the diagnostic report.
  final List<String> differences;
}
