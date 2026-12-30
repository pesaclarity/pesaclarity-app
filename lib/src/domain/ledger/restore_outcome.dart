/// What did not come back as it was when a deleted transaction was put
/// back (Phase 1, S4): what it pointed at is gone, or taken.
enum RestoreConflict {
  /// Its account is gone, so it cannot come back at all.
  accountGone,
  categoryGone,
  payeeGone,
  tagGone,

  /// The other side of its own transfer is paired with another now.
  transferTaken,

  /// A goal, debt or loan it was linked to is gone.
  linkGone,

  /// A tax it paid is gone.
  taxGone,

  /// A bill it was placed on is gone.
  billGone,

  /// A copy of it was read in since it was deleted: putting it back keeps
  /// the one there, so nothing counts twice (screen 4).
  copyKept,
}

/// Whether a deleted transaction came back, and what did not come back
/// with it.
class RestoreOutcome {
  const RestoreOutcome({required this.restored, this.conflicts = const {}});

  final bool restored;
  final Set<RestoreConflict> conflicts;
}
