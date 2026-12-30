import 'package:drift/drift.dart';

import '../../domain/ledger/own_transfers.dart';
import '../../domain/spaces/account_ownership.dart';
import '../../domain/spaces/space.dart';
import '../../domain/spaces/space_categories.dart';
import '../database/app_database.dart';
import 'account_owners_repository.dart';
import 'app_settings_repository.dart';
import 'category_seeds.dart';
import 'manual_records.dart';
import 'own_moves.dart';
import 'space_move_repository.dart';
import 'transactions_repository.dart';

/// Which way money went between the person's own spaces (R-17, D-28).
enum BetweenKind {
  /// From an account Personal owns to one a business owns.
  putIn,

  /// From an account a business owns to one Personal owns.
  payYourself,
}

/// One move between own spaces the app worked out from an own transfer,
/// kept in Personal so it can be put back as the transfer it was when an
/// owner changes.
class BetweenEntry {
  const BetweenEntry({
    required this.kind,
    required this.spaceId,
    required this.personalId,
    required this.personalAccountId,
    required this.accountId,
    required this.key,
    required this.evidence,
    required this.categoryId,
    this.priorCategoryId,
    this.priorRouteSource,
  });

  factory BetweenEntry.fromJson(Map<String, Object?> json) => BetweenEntry(
    kind: BetweenKind.values.byName(json['kind']! as String),
    spaceId: json['spaceId']! as String,
    personalId: json['personalId']! as int,
    personalAccountId: json['personalAccountId']! as int,
    accountId: json['accountId']! as int,
    key: json['key']! as String,
    evidence: PairEvidence.values.byName(json['evidence']! as String),
    categoryId: json['categoryId']! as int,
    priorCategoryId: json['priorCategoryId'] as int?,
    priorRouteSource: json['priorRouteSource'] as String?,
  );

  final BetweenKind kind;

  /// The business the money went to or came from.
  final String spaceId;

  /// The side that stays in Personal, and its account.
  final int personalId;
  final int personalAccountId;

  /// The account the business's side is on, in Personal, and that side's
  /// message key (its dedupe key, else its message hash).
  final int accountId;
  final String key;

  /// What proved the transfer, to prove it again when it is put back.
  final PairEvidence evidence;

  /// The category given to Personal's side, and what it had before.
  final int categoryId;
  final int? priorCategoryId;
  final String? priorRouteSource;

  Map<String, Object?> toJson() => {
    'kind': kind.name,
    'spaceId': spaceId,
    'personalId': personalId,
    'personalAccountId': personalAccountId,
    'accountId': accountId,
    'key': key,
    'evidence': evidence.name,
    'categoryId': categoryId,
    'priorCategoryId': priorCategoryId,
    'priorRouteSource': priorRouteSource,
  };
}

/// Where Personal keeps the moves between own spaces it worked out.
const betweenOwnSpacesKey = 'ownership.betweenSpaces';

/// The space [account] counts in by [owners]: its business when one owns
/// it outright and is still on [listed], else Personal.
String countsInOf(
  Account account,
  Map<AccountIdentity, AccountOwner> owners,
  Set<String> listed,
) {
  final owner = owners[identityOfRow(account)];
  if (owner == null || owner.state != OwnerState.exclusive) {
    return personalSpaceId;
  }
  final to = owner.spaceId!;
  return listed.contains(to) ? to : personalSpaceId;
}

/// A transfer pair in Personal that crosses its owners, before it is made
/// a move between spaces.
typedef BetweenPair = ({
  BetweenKind kind,
  String spaceId,
  TransactionRecord business,
  TransactionRecord personal,
  PairEvidence evidence,
});

/// Money between the person's own spaces, worked out from who owns each
/// side of an own transfer in Personal (R-17, D-28): a send from an
/// account Personal owns to one a business owns is Put money in there; the
/// reverse is Pay yourself. Only a transfer a code, a number or the person
/// proved counts; a guess kept from before is left as it is. The
/// business's side moves to the business on its owner's account; Personal's
/// stays, filed as money moved into or paid from the business, never as
/// spending or new income.
class BetweenOwnSpaces {
  BetweenOwnSpaces(this._db, {required this.open, required this.nameOf})
    : _settings = DriftAppSettingsRepository(_db);

  /// Personal's database.
  final AppDatabase _db;
  final Future<(AppDatabase, bool)> Function(String spaceId) open;
  final Future<String> Function(String spaceId) nameOf;
  final AppSettingsRepository _settings;

  Future<T> _with<T>(
    String spaceId,
    Future<T> Function(AppDatabase) work,
  ) async {
    final (db, close) = await open(spaceId);
    try {
      return await work(db);
    } finally {
      if (close) await db.close();
    }
  }

  /// The moves worked out so far.
  Future<List<BetweenEntry>> entries() async {
    final json = await _settings.readJson(betweenOwnSpacesKey);
    final list = json?['entries'];
    if (list is! List) return const [];
    return [
      for (final e in list)
        if (e is Map<String, Object?>) BetweenEntry.fromJson(e),
    ];
  }

  Future<void> _save(List<BetweenEntry> entries) =>
      _settings.writeJson(betweenOwnSpacesKey, {
        'entries': [for (final e in entries) e.toJson()],
      });

  static String? _keyOf(TransactionRecord tx) => tx.dedupeKey ?? tx.messageHash;

  /// The own transfers in Personal that cross its owners, by [countsIn].
  Future<List<BetweenPair>> crossing(
    String Function(Account account) countsIn,
  ) async {
    final accounts = {
      for (final a in await _db.select(_db.accounts).get()) a.id: a,
    };
    if (!accounts.values.any((a) => countsIn(a) != personalSpaceId)) {
      return const [];
    }
    final evidence = await readPairEvidence(_db);
    final paired = {
      for (final r in await (_db.select(
        _db.transactions,
      )..where((t) => t.transferPairId.isNotNull())).get())
        r.id: r,
    };
    final out = <BetweenPair>[];
    for (final o in paired.values) {
      if (o.direction != TransactionDirection.outflow) continue;
      final i = paired[o.transferPairId];
      if (i == null || i.transferPairId != o.id) continue;
      final proof = evidence[TransferPair(o.id, i.id)];
      if (proof == null || proof == PairEvidence.legacy) continue;
      final ao = accounts[o.accountId];
      final ai = accounts[i.accountId];
      if (ao == null || ai == null) continue;
      if (ao.type.isBetweenSpaces || ai.type.isBetweenSpaces) continue;
      final from = countsIn(ao);
      final to = countsIn(ai);
      final BetweenPair pair;
      if (from == personalSpaceId && to != personalSpaceId) {
        pair = (
          kind: BetweenKind.putIn,
          spaceId: to,
          business: i,
          personal: o,
          evidence: proof,
        );
      } else if (from != personalSpaceId && to == personalSpaceId) {
        pair = (
          kind: BetweenKind.payYourself,
          spaceId: from,
          business: o,
          personal: i,
          evidence: proof,
        );
      } else {
        // Within Personal, or between businesses: not money between
        // Personal and a business.
        continue;
      }
      // What the person placed stays, and a side with no message key
      // could not be found again to put the transfer back.
      if (pair.business.routeSource == routeByUser) continue;
      if (_keyOf(pair.business) == null) continue;
      out.add(pair);
    }
    return out;
  }

  /// Makes every own transfer that crosses its owners, by [countsIn], a
  /// move between spaces, and returns how many.
  Future<int> infer(String Function(Account account) countsIn) async {
    final pairs = await crossing(countsIn);
    if (pairs.isEmpty) return 0;
    final kept = [...await entries()];
    final mover = DriftSpaceMoveRepository(_db, open, nameOf: nameOf);
    var made = 0;
    for (final p in pairs) {
      final putIn = p.kind == BetweenKind.putIn;
      final theirs = await _with(
        p.spaceId,
        (db) => ensureCategory(db, putIn ? ownerCapitalSeed : ownerPaySeed),
      );
      await mover.move(
        p.business.id,
        p.spaceId,
        toCategoryId: theirs,
        routeSource: routeByAccount,
      );
      // A side the move could not take (kept by a savings app) stays a
      // transfer.
      final left = await (_db.select(
        _db.transactions,
      )..where((t) => t.id.equals(p.business.id))).getSingleOrNull();
      if (left != null) continue;
      final ours = await ensureCategory(
        _db,
        putIn ? putIntoBusinessSeed : payFromBusinessSeed,
      );
      await setCategoryOverride(_db, p.personal.id, ours);
      await _setRouteSource(p.personal.id, routeByAccount);
      kept.add(
        BetweenEntry(
          kind: p.kind,
          spaceId: p.spaceId,
          personalId: p.personal.id,
          personalAccountId: p.personal.accountId,
          accountId: p.business.accountId,
          key: _keyOf(p.business)!,
          evidence: p.evidence,
          categoryId: ours,
          priorCategoryId: p.personal.categoryOverrideId,
          priorRouteSource: p.personal.routeSource,
        ),
      );
      await _save(kept);
      made++;
    }
    return made;
  }

  /// Puts back as an own transfer each move whose sides, by [countsIn], no
  /// longer count in Personal and its business: the business's side comes
  /// back to Personal, Personal's side gets back the category it had, and
  /// the pair is proven as before. Returns how many.
  Future<int> undoStale(String Function(Account account) countsIn) async {
    final all = await entries();
    if (all.isEmpty) return 0;
    final accounts = {
      for (final a in await _db.select(_db.accounts).get()) a.id: a,
    };
    final kept = <BetweenEntry>[];
    var undone = 0;
    for (final e in all) {
      final theirs = accounts[e.accountId];
      final ours = accounts[e.personalAccountId];
      if (theirs == null || ours == null) continue;
      if (countsIn(theirs) == e.spaceId && countsIn(ours) == personalSpaceId) {
        kept.add(e);
        continue;
      }
      final mine = await (_db.select(
        _db.transactions,
      )..where((t) => t.id.equals(e.personalId))).getSingleOrNull();
      var back = await _businessSideHere(e);
      back ??= await _bringBack(e);
      if (back == null) {
        // Deleted in the business, or not there to bring back: the move
        // is over, and Personal's side stays as the person sees it.
        continue;
      }
      if (mine != null) {
        if (mine.categoryOverrideId == e.categoryId) {
          await setCategoryOverride(_db, mine.id, e.priorCategoryId);
        }
        if (mine.routeSource == routeByAccount) {
          await _setRouteSource(mine.id, e.priorRouteSource);
        }
        if (mine.transferPairId == null && back.transferPairId == null) {
          final putIn = e.kind == BetweenKind.putIn;
          await DriftTransactionsRepository(_db).saveTransferPairs([
            putIn
                ? TransferPair(mine.id, back.id)
                : TransferPair(back.id, mine.id),
          ], evidence: e.evidence);
        }
      }
      undone++;
    }
    if (undone > 0 || kept.length != all.length) await _save(kept);
    return undone;
  }

  Future<TransactionRecord?> _businessSideHere(BetweenEntry e) =>
      (_db.select(_db.transactions)
            ..where(
              (t) =>
                  t.accountId.equals(e.accountId) &
                  (t.dedupeKey.equals(e.key) | t.messageHash.equals(e.key)),
            )
            ..limit(1))
          .getSingleOrNull();

  /// Brings the business's side of [e] back to Personal from the business
  /// it was moved to, if it is still there.
  Future<TransactionRecord?> _bringBack(BetweenEntry e) async {
    try {
      await _with(e.spaceId, (db) async {
        final a = db.accounts;
        final t = db.transactions;
        final row =
            await (db.select(t).join([
                    innerJoin(a, a.id.equalsExp(t.accountId)),
                  ])
                  ..where(
                    a.type.equalsValue(AccountType.ownersAccount) &
                        a.linkedSpaceId.equals(personalSpaceId) &
                        a.linkedAccountId.equals(e.accountId) &
                        t.dedupeKey.equals(e.key),
                  )
                  ..limit(1))
                .getSingleOrNull();
        if (row == null) return;
        await DriftSpaceMoveRepository(
          db,
          open,
          sourceSpaceId: e.spaceId,
          nameOf: nameOf,
        ).move(row.readTable(t).id, personalSpaceId, routeSource: null);
      });
    } on Object {
      // The business cannot be opened (deleted): nothing to bring back.
      return null;
    }
    return _businessSideHere(e);
  }

  Future<void> _setRouteSource(int id, String? routeSource) =>
      (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(routeSource: Value(routeSource)),
      );
}
