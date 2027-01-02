import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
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
///
/// [source] is the database [original] lives in: what it holds, and what
/// the copy holds, are kept as the move's [SpaceMoves.fingerprint] (D-41).
Future<String> recordMove(
  AppDatabase target, {
  required AppDatabase source,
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
  if (targetTransactionId != null) {
    await _countAgainIfHeldBack(target, targetTransactionId);
  }
  final copy = targetTransactionId == null
      ? null
      : await (target.select(
          target.transactions,
        )..where((t) => t.id.equals(targetTransactionId))).getSingleOrNull();
  final print = MovePrint(
    money: await moneyPrint(source, original),
    filing: await filingPrint(source, original),
    copy: copy == null ? null : await moneyPrint(target, copy),
  );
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
          fingerprint: Value(print.toString()),
          state: 'copied',
          createdAt: at,
          updatedAt: at,
        ),
      );
  return id;
}

/// A copy an earlier move left out of totals when the person kept the
/// original where it was (`kept_here`, D-41) counts again once a new move
/// takes it as its copy: otherwise the money would count nowhere.
Future<void> _countAgainIfHeldBack(AppDatabase target, int copyId) async {
  final heldBack =
      await (target.select(target.spaceMoves)..where(
            (m) =>
                m.targetTransactionId.equals(copyId) &
                m.resolution.equals('kept_here'),
          ))
          .get();
  if (heldBack.isEmpty) return;
  await (target.update(target.transactions)..where((t) => t.id.equals(copyId)))
      .write(const TransactionsCompanion(hiddenFromTotals: Value(false)));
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

/// Stops move [operationId] in [target] at once as `failed`, with [why]:
/// trying again cannot help (D-41). It waits for the person ([settleMove]).
Future<void> markMoveConflict(
  AppDatabase target,
  String operationId,
  String why,
) =>
    (target.update(
      target.spaceMoves,
    )..where((m) => m.operationId.equals(operationId))).write(
      SpaceMovesCompanion(
        state: const Value('failed'),
        error: Value(why),
        updatedAt: Value(DateTime.now()),
      ),
    );

/// The moves into [db] not yet finished and checked: `copied`, oldest
/// first. `failed` ones wait for the person ([movesToSettle]).
Future<List<SpaceMoveRow>> unfinishedMoves(AppDatabase db) =>
    (db.select(db.spaceMoves)
          ..where((m) => m.state.equals('copied'))
          ..orderBy([(m) => OrderingTerm.asc(m.id)]))
        .get();

/// The moves into [db] that stopped and wait for the person: `failed` and
/// not yet settled ([SpaceMoves.resolution] null), oldest first (D-41).
Future<List<SpaceMoveRow>> movesToSettle(AppDatabase db) =>
    (db.select(db.spaceMoves)
          ..where((m) => m.state.equals('failed') & m.resolution.isNull())
          ..orderBy([(m) => OrderingTerm.asc(m.id)]))
        .get();

/// Whether any move between [spaceId] and another space, recorded in [db],
/// is not finished: still `copied`, or `failed` and not settled (D-41).
/// Moves recorded in [db] came INTO it; [fromSpace] narrows them to those
/// from one space.
Future<bool> hasOpenMoves(AppDatabase db, {String? fromSpace}) async {
  final query = db.selectOnly(db.spaceMoves)
    ..addColumns([db.spaceMoves.id])
    ..where(
      (db.spaceMoves.state.equals('copied') |
              (db.spaceMoves.state.equals('failed') &
                  db.spaceMoves.resolution.isNull())) &
          (fromSpace == null
              ? const Constant(true)
              : db.spaceMoves.sourceSpaceId.equals(fromSpace)),
    )
    ..limit(1);
  return (await query.get()).isNotEmpty;
}

/// What a move's original and copy held when the copy was written (D-41):
/// [money] and [filing] of the original, and [copy], the money of the copy
/// (null when the move writes none). Kept as `m:..;f:..;c:..`.
class MovePrint {
  const MovePrint({required this.money, required this.filing, this.copy});

  final String money;
  final String filing;
  final String? copy;

  /// Reads [text] as kept; null for moves recorded before version 117.
  static MovePrint? parse(String? text) {
    if (text == null) return null;
    final parts = {
      for (final part in text.split(';'))
        if (part.length > 2 && part[1] == ':') part[0]: part.substring(2),
    };
    final money = parts['m'];
    final filing = parts['f'];
    if (money == null || filing == null) return null;
    return MovePrint(money: money, filing: filing, copy: parts['c']);
  }

  @override
  String toString() => 'm:$money;f:$filing${copy == null ? '' : ';c:$copy'}';
}

/// The money [tx] moves, in [db]: account, time, amount, direction, kind,
/// fee, currency and rate, interest part, own-transfer pairing, whether it
/// counts, and its split's amounts. Hashed; the same fields give the same
/// text on every phone.
Future<String> moneyPrint(AppDatabase db, TransactionRecord tx) async {
  final parts = await _partsOf(db, tx.id);
  return _hash([
    tx.accountId,
    tx.occurredAt.toUtc().microsecondsSinceEpoch,
    tx.amountMinor,
    tx.direction.name,
    tx.kind?.name,
    tx.feeMinor,
    tx.currency,
    tx.fxRateMicros,
    tx.fxRateCurrency,
    tx.fxRateNum,
    tx.fxRateDen,
    tx.interestPartMinor,
    tx.transferPairId,
    tx.hiddenFromTotals,
    for (final p in parts) [p.position, p.amountMinor],
  ]);
}

/// How [tx] is filed, in [db]: the category the person chose, payee, debt,
/// loan to a friend, and its split's categories and spaces. Hashed. A
/// category the app only guessed is left out: guessing again changes
/// nothing the person did.
Future<String> filingPrint(AppDatabase db, TransactionRecord tx) async {
  final parts = await _partsOf(db, tx.id);
  return _hash([
    tx.categoryOverrideId,
    tx.payeeId,
    tx.debtId,
    tx.lentLoanId,
    for (final p in parts) [p.position, p.categoryId, p.spaceId, p.costType],
  ]);
}

Future<List<TransactionPartRow>> _partsOf(AppDatabase db, int id) =>
    (db.select(db.transactionParts)
          ..where((p) => p.transactionId.equals(id))
          ..orderBy([(p) => OrderingTerm.asc(p.position)]))
        .get();

String _hash(List<Object?> fields) =>
    sha256.convert(utf8.encode(jsonEncode(fields))).toString().substring(0, 32);

/// Whether [tx] in [source] is still the original that move [row]
/// recorded (D-41): the same id (never reused) and, for moves recorded
/// from version 117, the same money and filing; before 117, the same
/// amount and time. The filing of a `for_me` or `for_business` original is
/// what its own finish step changes, so only its money is compared.
Future<bool> isOriginalOf(
  SpaceMoveRow row,
  TransactionRecord tx,
  AppDatabase source,
) async {
  if (tx.id != row.sourceTransactionId) return false;
  final print = MovePrint.parse(row.fingerprint);
  if (print == null) {
    return tx.amountMinor == row.amountMinor && tx.occurredAt == row.occurredAt;
  }
  if (await moneyPrint(source, tx) != print.money) return false;
  if (row.kind == MoveKind.forMe || row.kind == MoveKind.forBusiness) {
    return true;
  }
  return await filingPrint(source, tx) == print.filing;
}

/// What is wrong with move [row]'s copy in [target], or null when it is
/// whole: there, and for moves recorded from version 117, holding the
/// money it held when it was written (D-41). A copy filed again (another
/// category) is still whole: the money is the same.
Future<String?> copyProblem(SpaceMoveRow row, AppDatabase target) async {
  final id = row.targetTransactionId;
  if (id == null) return null;
  final copy = await (target.select(
    target.transactions,
  )..where((t) => t.id.equals(id))).getSingleOrNull();
  if (copy == null) return 'the copy is missing';
  final kept = MovePrint.parse(row.fingerprint)?.copy;
  if (kept != null && await moneyPrint(target, copy) != kept) {
    return 'the copy changed since it was written';
  }
  return null;
}

/// Moves out of one space run one at a time (HX-12): routing on a new
/// message and the catch-up after opening can otherwise move the same rows
/// at once. The turn belongs to the space's id, not to one connection to
/// its file (D-41): every connection the app opens to a space, the open
/// space's or one opened for a move or the catch-up, waits for the same
/// turn. A move inside a move (on to a third space) takes that space's
/// turn; one from the same space runs inside the turn it was started in.
///
/// The app reads and moves in one process: no background isolate opens a
/// space, so a turn kept in memory covers every connection there is.
abstract final class MoveLock {
  static final _tails = <String, Future<void>>{};
  static final _held = Object();

  static Future<T> run<T>(String spaceId, Future<T> Function() work) {
    final held = Zone.current[_held] as Set<String>? ?? const {};
    if (held.contains(spaceId)) return work();
    final done = Completer<void>();
    final before = _tails[spaceId] ?? Future<void>.value();
    _tails[spaceId] = done.future;
    return before.then(
      (_) =>
          runZoned(
            work,
            zoneValues: {
              _held: {...held, spaceId},
            },
          ).whenComplete(() {
            done.complete();
            if (identical(_tails[spaceId], done.future)) _tails.remove(spaceId);
          }),
    );
  }
}
