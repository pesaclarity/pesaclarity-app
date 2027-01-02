import '../../../domain/spaces/move_outcome.dart';

/// What the person is told after moving to [space] (D-41): how many moved,
/// stayed, wait to finish or stopped, never "Moved" for one that did not,
/// nor "Nothing moved" once any has.
String moveNote(String space, Map<MoveOutcome, int> outcomes) {
  final moved = outcomes[MoveOutcome.moved] ?? 0;
  final stayed = outcomes[MoveOutcome.unchanged] ?? 0;
  final waiting = outcomes[MoveOutcome.waiting] ?? 0;
  final stopped = outcomes[MoveOutcome.stopped] ?? 0;
  final total = moved + stayed + waiting + stopped;
  if (total == 0) return 'Nothing moved.';
  if (moved == total) return 'Moved to $space.';
  if (stayed == total) {
    return total == 1
        ? 'Nothing moved: it stays here.'
        : 'Nothing moved: they stay here.';
  }
  return [
    if (moved > 0) '$moved moved to $space.',
    if (stayed > 0) '$stayed stayed here.',
    if (waiting > 0) '$waiting finish moving when the app opens again.',
    if (stopped > 0) '$stopped stopped: see Account ownership.',
  ].join(' ');
}

/// [moveNote] for one move.
String oneMoveNote(String space, MoveOutcome outcome) =>
    moveNote(space, {outcome: 1});

/// Why [move] stopped and where its money counts meanwhile, for Moves to
/// check (D-41): [from] and [to] are the two spaces' names.
String stoppedMoveNote(StoppedMove move, String from, String to) {
  final why = switch (move.reason) {
    'the original changed after it was copied' =>
      'Changed in $from after it was copied.',
    'the copy is missing' => 'The copy in $to is gone.',
    'the copy changed since it was written' => 'The copy in $to was changed.',
    'the copy is missing and the original is gone' =>
      'Gone from both spaces. Recently deleted in each may have it.',
    _ => 'It could not finish.',
  };
  final counts = move.originalThere
      ? move.copyThere
            ? 'It counts in $from. The copy in $to is left out of totals.'
            : 'It counts in $from.'
      : move.copyThere
      ? 'It counts in $to.'
      : '';
  return [why, counts].where((s) => s.isNotEmpty).join(' ');
}
