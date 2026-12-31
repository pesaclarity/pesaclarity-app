import 'dart:async';
import 'dart:math';

import 'package:drift/drift.dart';

import '../database/app_database.dart';

/// The kinds of move a [SpaceMoves] row records (D-29).
abstract final class MoveKind {
  static const switchAway = 'switch_away';
  static const switchBack = 'switch_back';
  static const moveHome = 'move_home';
  static const moveOutright = 'move_outright';
  static const forMe = 'for_me';
  static const forBusiness = 'for_business';
}

/// How many times a move cut short is tried again before it shows as
/// failed.
const moveAttemptLimit = 5;

final _random = Random.secure();

/// A new move's id: 128 random bits, as hex.
String newMoveId() =>
    [for (var i = 0; i < 16; i++) _random.nextInt(256).toRadixString(16)]
        .map((h) => h.padLeft(2, '0'))
        .join();

/// Records in [target], inside the database transaction that writes the
/// copy there, that transaction [sourceTransactionId] of [sourceSpaceId]
/// moved here as [targetTransactionId]. Returns the move's id.
Future<String> recordMove(
  AppDatabase target, {
  required String kind,
  required String sourceSpaceId,
  required TransactionRecord original,
  int? targetTransactionId,
  String? linkId,
  bool keptInFirefly = false,
  DateTime? now,
}) async {
  final at = now ?? DateTime.now();
  final id = newMoveId();
  await target
      .into(target.spaceMoves)
      .insert(
        SpaceMovesCompanion.insert(
          operationId: id,
          kind: kind,
          sourceSpaceId: sourceSpaceId,
          sourceTransactionId: original.id,
          targetTransactionId: Value(targetTransactionId),
          amountMinor: original.amountMinor,
          occurredAt: original.occurredAt,
          linkId: Value(linkId),
          keptInFirefly: Value(keptInFirefly),
          state: 'copied',
          createdAt: at,
          updatedAt: at,
        ),
      );
  return id;
}

/// Marks move [operationId] in [target] as finished and checked.
Future<void> markMoveVerified(AppDatabase target, String operationId) =>
    (target.update(
      target.spaceMoves,
    )..where((m) => m.operationId.equals(operationId))).write(
      SpaceMovesCompanion(
        state: const Value('verified'),
        error: const Value(null),
        updatedAt: Value(DateTime.now()),
      ),
    );

/// Counts a failed attempt to finish move [operationId] in [target],
/// keeping it `copied` to try again until [moveAttemptLimit], then
/// `failed`.
Future<void> markMoveAttemptFailed(
  AppDatabase target,
  String operationId,
  Object error,
) async {
  final row = await (target.select(
    target.spaceMoves,
  )..where((m) => m.operationId.equals(operationId))).getSingleOrNull();
  if (row == null) return;
  final attempts = row.attempts + 1;
  await (target.update(
    target.spaceMoves,
  )..where((m) => m.operationId.equals(operationId))).write(
    SpaceMovesCompanion(
      attempts: Value(attempts),
      state: Value(attempts >= moveAttemptLimit ? 'failed' : 'copied'),
      error: Value('$error'),
      updatedAt: Value(DateTime.now()),
    ),
  );
}

/// The moves into [db] not yet finished and checked: `copied`, oldest
/// first. `failed` ones wait for the person (shown on Account ownership).
Future<List<SpaceMoveRow>> unfinishedMoves(AppDatabase db) =>
    (db.select(db.spaceMoves)
          ..where((m) => m.state.equals('copied'))
          ..orderBy([(m) => OrderingTerm.asc(m.id)]))
        .get();

/// Whether [tx] is still the original that move [row] recorded: the same
/// id (never reused), amount and time.
bool isOriginalOf(SpaceMoveRow row, TransactionRecord tx) =>
    tx.id == row.sourceTransactionId &&
    tx.amountMinor == row.amountMinor &&
    tx.occurredAt == row.occurredAt;

/// Moves out of one space's database run one at a time (HX-12): routing on
/// a new message and the catch-up after opening can otherwise move the same
/// rows at once. A move inside a move (on to a third space, from another
/// database) takes that database's turn; one from the same database runs
/// inside the turn it was started in.
abstract final class MoveLock {
  static final _tails = Expando<Future<void>>('move lock');
  static final _held = Object();

  static Future<T> run<T>(Object database, Future<T> Function() work) {
    final held = Zone.current[_held] as Set<Object>? ?? const {};
    if (held.contains(database)) return work();
    final done = Completer<void>();
    final before = _tails[database] ?? Future<void>.value();
    _tails[database] = done.future;
    return before.then(
      (_) => runZoned(
        work,
        zoneValues: {
          _held: {...held, database},
        },
      ).whenComplete(done.complete),
    );
  }
}
