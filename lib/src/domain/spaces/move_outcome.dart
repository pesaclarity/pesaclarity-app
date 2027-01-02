// How a move between spaces turned out, and how the person settles one
// that stopped (D-41).
library;

/// How a move turned out (D-41), for what the person is told.
enum MoveOutcome {
  /// Finished and checked: it is in the other space only.
  moved,

  /// Nothing moved: it stays where it is (held, a savings payment, already
  /// there, or gone).
  unchanged,

  /// The copy is there and the original not yet gone: finished on the next
  /// start.
  waiting,

  /// Stopped for the person to settle ([MoveSettlement]); the original
  /// stays and counts.
  stopped,
}

/// How the person settles a move that stopped (D-41).
enum MoveSettlement { keepHere, useCopy, tryAgain }

/// A move that stopped, as the person sees it (D-41): what it was, where
/// from and to, and why it stopped.
class StoppedMove {
  const StoppedMove({
    required this.operationId,
    required this.fromSpaceId,
    required this.toSpaceId,
    required this.amountMinor,
    required this.currency,
    required this.occurredAt,
    required this.reason,
    required this.originalThere,
    required this.copyThere,
    this.name,
  });

  final String operationId;
  final String fromSpaceId;
  final String toSpaceId;
  final int amountMinor;
  final String currency;
  final DateTime occurredAt;

  /// Who it was paid to or from, as the original (or else the copy) says.
  final String? name;

  /// Why it stopped, as recorded: "the original changed after it was
  /// copied", "the copy is missing", and so on.
  final String reason;

  /// Whether the original is still in [fromSpaceId] (it counts there).
  final bool originalThere;

  /// Whether the copy is in [toSpaceId] (left out of totals there).
  final bool copyThere;

  /// Whether "Use the copy" can be offered: only with the copy there.
  bool get canUseCopy => copyThere;
}
