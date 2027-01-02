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
import 'route_memory.dart';
import 'space_move_repository.dart';
import 'transactions_repository.dart';

/// Which way money went between Personal and a business (R-17, D-28).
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

/// Both sides of one own transfer between two accounts one business owns
/// outright, moved there together and paired again there (D-28), kept in
/// Personal so they come back as one transfer when an owner changes.
class TogetherEntry {
  const TogetherEntry({
    required this.spaceId,
    required this.outAccountId,
    required this.outKey,
    required this.inAccountId,
    required this.inKey,
    required this.evidence,
  });

  factory TogetherEntry.fromJson(Map<String, Object?> json) => TogetherEntry(
    spaceId: json['spaceId']! as String,
    outAccountId: json['outAccountId']! as int,
    outKey: json['outKey']! as String,
    inAccountId: json['inAccountId']! as int,
    inKey: json['inKey']! as String,
    evidence: PairEvidence.values.byName(json['evidence']! as String),
  );

  /// The business both accounts count in.
  final String spaceId;

  /// Each side's account, in Personal, and its message key.
  final int outAccountId;
  final String outKey;
  final int inAccountId;
  final String inKey;
  final PairEvidence evidence;

  /// Whether [other] is the same transfer.
  bool same(TogetherEntry other) =>
      other.spaceId == spaceId &&
      other.outAccountId == outAccountId &&
      other.outKey == outKey &&
      other.inAccountId == inAccountId &&
      other.inKey == inKey;

  Map<String, Object?> toJson() => {
    'spaceId': spaceId,
    'outAccountId': outAccountId,
    'outKey': outKey,
    'inAccountId': inAccountId,
    'inKey': inKey,
    'evidence': evidence.name,
  };
}

/// How many payments, and their money in and out, as a preview counts
/// them.
typedef SideTotals = ({int count, int inMinor, int outMinor});

const SideTotals noSideTotals = (count: 0, inMinor: 0, outMinor: 0);

SideTotals addTotals(SideTotals a, SideTotals b) => (
  count: a.count + b.count,
  inMinor: a.inMinor + b.inMinor,
  outMinor: a.outMinor + b.outMinor,
);

SideTotals _totalsOf(TransactionRecord r) =>
    r.direction == TransactionDirection.inflow
    ? (count: 1, inMinor: r.amountMinor, outMinor: 0)
    : (count: 1, inMinor: 0, outMinor: r.amountMinor + r.feeMinor);

/// What changing one account's owner does to own transfers (R-17, D-28),
/// for Move preview: money between spaces, payments that move as one
/// transfer, and the payments an ordinary count must leave out so none is
/// counted twice.
class BetweenOutcome {
  const BetweenOutcome({
    this.putIn = noSideTotals,
    this.paidYourself = noSideTotals,
    this.moving = noSideTotals,
    this.skipPersonal = const {},
    this.skipElsewhere = const {},
  });

  /// Put money in and Pay yourself, each by the amount moved.
  final SideTotals putIn;
  final SideTotals paidYourself;

  /// Sides of own transfers that change space.
  final SideTotals moving;

  /// Payments in Personal, by id, and in each business, by message key,
  /// already counted here.
  final Set<int> skipPersonal;
  final Map<String, Set<String>> skipElsewhere;
}

/// Where both sides of an own transfer end up, by where each account
/// counts.
enum _Lands {
  /// Put money in, in the business.
  putIn,

  /// Pay yourself, from the business.
  payYourself,

  /// Both in one business, as one transfer.
  together,

  /// Both in Personal, as one transfer: within Personal, or between two
  /// businesses.
  personal,
}

({_Lands lands, String space}) _land(String from, String to) {
  if (from == personalSpaceId && to != personalSpaceId) {
    return (lands: _Lands.putIn, space: to);
  }
  if (from != personalSpaceId && to == personalSpaceId) {
    return (lands: _Lands.payYourself, space: from);
  }
  if (from == to) return (lands: _Lands.together, space: from);
  return (lands: _Lands.personal, space: personalSpaceId);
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

/// A transfer pair in Personal between two accounts one business owns,
/// before it moves there.
typedef TogetherPair = ({
  String spaceId,
  TransactionRecord out,
  TransactionRecord into,
  PairEvidence evidence,
});

typedef _Proven = ({
  TransactionRecord out,
  TransactionRecord into,
  PairEvidence evidence,
  Account outAccount,
  Account inAccount,
});

/// Money between the person's own spaces, worked out from who owns each
/// side of an own transfer in Personal (R-17, D-28): a send from an
/// account Personal owns to one a business owns is Put money in there; the
/// reverse is Pay yourself; a send between two accounts one business owns
/// moves there whole, still one transfer. Only a transfer a code, a number
/// or the person proved counts; a guess kept from before is left as it is.
/// The business's side moves to the business on its owner's account;
/// Personal's stays, filed as money moved into or paid from the business,
/// never as spending or new income.
class BetweenOwnSpaces {
  BetweenOwnSpaces(this._db, {required this.open, required this.nameOf})
    : _settings = DriftAppSettingsRepository(_db),
      _memory = RouteMemory(_db);

  /// Personal's database.
  final AppDatabase _db;
  final Future<(AppDatabase, bool)> Function(String spaceId) open;
  final Future<String> Function(String spaceId) nameOf;
  final AppSettingsRepository _settings;
  final RouteMemory _memory;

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

  Future<({List<BetweenEntry> entries, List<TogetherEntry> together})>
  _read() async {
    final json = await _settings.readJson(betweenOwnSpacesKey);
    List<Map<String, Object?>> listOf(String key) => [
      if (json?[key] case final List<Object?> list)
        for (final e in list)
          if (e is Map<String, Object?>) e,
    ];
    return (
      entries: [for (final e in listOf('entries')) BetweenEntry.fromJson(e)],
      together: [for (final e in listOf('together')) TogetherEntry.fromJson(e)],
    );
  }

  /// The moves between Personal and a business worked out so far.
  Future<List<BetweenEntry>> entries() async => (await _read()).entries;

  /// The transfers moved whole into a business so far.
  Future<List<TogetherEntry>> together() async => (await _read()).together;

  Future<void> _save(
    List<BetweenEntry> entries,
    List<TogetherEntry> together,
  ) => _settings.writeJson(betweenOwnSpacesKey, {
    'entries': [for (final e in entries) e.toJson()],
    'together': [for (final e in together) e.toJson()],
  });

  static String? _keyOf(TransactionRecord tx) => tx.dedupeKey ?? tx.messageHash;

  Future<Map<int, Account>> _accounts() async => {
    for (final a in await _db.select(_db.accounts).get()) a.id: a,
  };

  /// Every own transfer in Personal that a code, a number or the person
  /// proved, between two of its own accounts.
  Future<List<_Proven>> _proven(Map<int, Account> accounts) async {
    final evidence = await readPairEvidence(_db);
    final paired = {
      for (final r in await (_db.select(
        _db.transactions,
      )..where((t) => t.transferPairId.isNotNull())).get())
        r.id: r,
    };
    final out = <_Proven>[];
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
      out.add((
        out: o,
        into: i,
        evidence: proof,
        outAccount: ao,
        inAccount: ai,
      ));
    }
    return out;
  }

  /// Whether [r] may move by its account's owner and be found again: not
  /// placed by the person, and with a message key.
  static bool _movable(TransactionRecord r) =>
      r.routeSource != routeByUser && _keyOf(r) != null;

  /// The own transfers in Personal that cross its owners, by [countsIn].
  Future<List<BetweenPair>> crossing(
    String Function(Account account) countsIn,
  ) async {
    final accounts = await _accounts();
    if (!accounts.values.any((a) => countsIn(a) != personalSpaceId)) {
      return const [];
    }
    final out = <BetweenPair>[];
    for (final p in await _proven(accounts)) {
      final land = _land(countsIn(p.outAccount), countsIn(p.inAccount));
      final BetweenPair pair;
      switch (land.lands) {
        case _Lands.putIn:
          pair = (
            kind: BetweenKind.putIn,
            spaceId: land.space,
            business: p.into,
            personal: p.out,
            evidence: p.evidence,
          );
        case _Lands.payYourself:
          pair = (
            kind: BetweenKind.payYourself,
            spaceId: land.space,
            business: p.out,
            personal: p.into,
            evidence: p.evidence,
          );
        case _Lands.together || _Lands.personal:
          continue;
      }
      if (_movable(pair.business)) out.add(pair);
    }
    return out;
  }

  /// The own transfers in Personal between two accounts one business owns,
  /// by [countsIn].
  Future<List<TogetherPair>> sameBusiness(
    String Function(Account account) countsIn,
  ) async {
    final accounts = await _accounts();
    if (!accounts.values.any((a) => countsIn(a) != personalSpaceId)) {
      return const [];
    }
    return [
      for (final p in await _proven(accounts))
        if (_land(countsIn(p.outAccount), countsIn(p.inAccount)) case (
          lands: _Lands.together,
          :final space,
        ))
          if (_movable(p.out) && _movable(p.into))
            (spaceId: space, out: p.out, into: p.into, evidence: p.evidence),
    ];
  }

  /// Makes every own transfer that crosses its owners, by [countsIn], a
  /// move between spaces, and returns how many.
  ///
  /// Personal's side is filed and the move is saved in one transaction
  /// before the business's side moves, and that move is journaled (HX-11):
  /// a stop at any point leaves either nothing done, or Personal's side
  /// filed with the pair still proven, which the next run finds again and
  /// finishes, never a half that counts as spending or income.
  Future<int> infer(String Function(Account account) countsIn) async {
    final pairs = await crossing(countsIn);
    if (pairs.isEmpty) return 0;
    final mover = DriftSpaceMoveRepository(_db, open, nameOf: nameOf);
    var made = 0;
    for (final p in pairs) {
      final putIn = p.kind == BetweenKind.putIn;
      final key = _keyOf(p.business)!;
      final theirs = await _with(
        p.spaceId,
        (db) => ensureCategory(db, putIn ? ownerCapitalSeed : ownerPaySeed),
      );
      final entry = await _db.transaction(() async {
        final kept = await _read();
        // Saved by a run that stopped before the move: finish it.
        final earlier = kept.entries
            .where((e) => e.accountId == p.business.accountId && e.key == key)
            .firstOrNull;
        if (earlier != null) return earlier;
        final ours = await ensureCategory(
          _db,
          putIn ? putIntoBusinessSeed : payFromBusinessSeed,
        );
        final entry = BetweenEntry(
          kind: p.kind,
          spaceId: p.spaceId,
          personalId: p.personal.id,
          personalAccountId: p.personal.accountId,
          accountId: p.business.accountId,
          key: key,
          evidence: p.evidence,
          categoryId: ours,
          priorCategoryId: p.personal.categoryOverrideId,
          priorRouteSource: p.personal.routeSource,
        );
        await setCategoryOverride(_db, p.personal.id, ours);
        await _setRouteSource(p.personal.id, routeByAccount);
        await _save([...kept.entries, entry], kept.together);
        return entry;
      });
      await _memory.remember([p.business.id]);
      await mover.move(
        p.business.id,
        p.spaceId,
        toCategoryId: theirs,
        routeSource: routeByAccount,
      );
      if (await _byId(p.business.id) != null) {
        // A side the move could not take (kept by a savings app) stays a
        // transfer: Personal's side goes back as it was, with the entry.
        await _db.transaction(() async {
          final mine = await _byId(entry.personalId);
          if (mine != null) {
            if (mine.categoryOverrideId == entry.categoryId) {
              await setCategoryOverride(_db, mine.id, entry.priorCategoryId);
            }
            if (mine.routeSource == routeByAccount) {
              await _setRouteSource(mine.id, entry.priorRouteSource);
            }
          }
          final kept = await _read();
          await _save([
            for (final e in kept.entries)
              if (!(e.accountId == entry.accountId && e.key == entry.key)) e,
          ], kept.together);
        });
        continue;
      }
      made++;
    }
    return made;
  }

  /// Moves every own transfer between two accounts one business owns, by
  /// [countsIn], to that business, both sides, and pairs them again there.
  /// Returns how many.
  ///
  /// Each is saved before either side moves (HX-11), so a stop between
  /// the two moves is finished on the next run ([_finishTogether]): never
  /// one side in the business and the other left alone in Personal.
  Future<int> keepTogether(String Function(Account account) countsIn) async {
    final mover = DriftSpaceMoveRepository(_db, open, nameOf: nameOf);
    final accounts = await _accounts();
    var made = 0;
    // Moves a run that stopped left half done, where they still belong.
    for (final t in (await _read()).together) {
      final ao = accounts[t.outAccountId];
      final ai = accounts[t.inAccountId];
      if (ao == null || ai == null) continue;
      if (countsIn(ao) != t.spaceId || countsIn(ai) != t.spaceId) continue;
      final outHere = await _here(t.outAccountId, t.outKey);
      final inHere = await _here(t.inAccountId, t.inKey);
      if (outHere == null && inHere == null) {
        // Both moved: pair them there if the stop came before that.
        await _pairThere(t, clearCategory: false);
        continue;
      }
      if (await _finishTogether(t, mover, clearCategory: false)) made++;
    }
    final pairs = await sameBusiness(countsIn);
    for (final p in pairs) {
      final entry = TogetherEntry(
        spaceId: p.spaceId,
        outAccountId: p.out.accountId,
        outKey: _keyOf(p.out)!,
        inAccountId: p.into.accountId,
        inKey: _keyOf(p.into)!,
        evidence: p.evidence,
      );
      await _db.transaction(() async {
        final kept = await _read();
        if (kept.together.any((t) => t.same(entry))) return;
        await _save(kept.entries, [...kept.together, entry]);
      });
      await _memory.remember([p.out.id, p.into.id]);
      if (await _finishTogether(
        entry,
        mover,
        clearCategory: p.into.categoryOverrideId == null,
      )) {
        made++;
      }
    }
    return made;
  }

  /// Moves what is left in Personal of [t] to its business, out side
  /// first, and pairs the two there. When a side cannot move (kept by a
  /// savings app), both stay in Personal as one transfer and [t] is
  /// dropped. Whether both are now in the business.
  Future<bool> _finishTogether(
    TogetherEntry t,
    DriftSpaceMoveRepository mover, {
    required bool clearCategory,
  }) async {
    Future<bool> moved(int accountId, String key) async {
      final here = await _here(accountId, key);
      if (here == null) return true;
      await mover.move(here.id, t.spaceId, routeSource: routeByAccount);
      return await _byId(here.id) == null;
    }

    if (!await moved(t.outAccountId, t.outKey) ||
        !await moved(t.inAccountId, t.inKey)) {
      // A side could not move: both stay, one transfer.
      final out =
          await _here(t.outAccountId, t.outKey) ??
          await _bringBack(t.spaceId, t.outAccountId, t.outKey);
      final into =
          await _here(t.inAccountId, t.inKey) ??
          await _bringBack(t.spaceId, t.inAccountId, t.inKey);
      await _db.transaction(() async {
        if (out != null &&
            into != null &&
            out.transferPairId == null &&
            into.transferPairId == null) {
          await DriftTransactionsRepository(_db).saveTransferPairs([
            TransferPair(out.id, into.id),
          ], evidence: t.evidence);
        }
        final kept = await _read();
        await _save(kept.entries, [
          for (final e in kept.together)
            if (!e.same(t)) e,
        ]);
      });
      return false;
    }
    await _pairThere(t, clearCategory: clearCategory);
    return true;
  }

  /// Pairs [t]'s two sides again in its business, unless they already are.
  /// With [clearCategory], the side coming in loses the category the move
  /// gave it: a transfer is not a sale.
  Future<void> _pairThere(TogetherEntry t, {required bool clearCategory}) =>
      _with(t.spaceId, (db) async {
        final o = await _rowIn(db, t.outAccountId, t.outKey);
        final i = await _rowIn(db, t.inAccountId, t.inKey);
        if (o == null || i == null) return;
        await db.transaction(() async {
          if (o.transferPairId == null && i.transferPairId == null) {
            await DriftTransactionsRepository(db).saveTransferPairs([
              TransferPair(o.id, i.id),
            ], evidence: t.evidence);
          }
          if (clearCategory) await setCategoryOverride(db, i.id, null);
        });
      });

  /// Puts back as an own transfer in Personal each move whose accounts, by
  /// [countsIn], no longer count where it went: the business's sides come
  /// back to Personal, Personal's side gets back the category and answer it
  /// had (unless the person changed them since), and the pair is proven as
  /// before. Returns how many.
  Future<int> undoStale(String Function(Account account) countsIn) async {
    final kept = await _read();
    if (kept.entries.isEmpty && kept.together.isEmpty) return 0;
    final accounts = await _accounts();
    final entries = <BetweenEntry>[];
    final together = <TogetherEntry>[];
    var undone = 0;
    for (final e in kept.entries) {
      final theirs = accounts[e.accountId];
      final ours = accounts[e.personalAccountId];
      if (theirs == null || ours == null) continue;
      if (countsIn(theirs) == e.spaceId && countsIn(ours) == personalSpaceId) {
        entries.add(e);
        continue;
      }
      final mine = await _byId(e.personalId);
      final back =
          await _here(e.accountId, e.key) ??
          await _bringBack(e.spaceId, e.accountId, e.key);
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
    for (final t in kept.together) {
      final ao = accounts[t.outAccountId];
      final ai = accounts[t.inAccountId];
      if (ao == null || ai == null) continue;
      if (countsIn(ao) == t.spaceId && countsIn(ai) == t.spaceId) {
        together.add(t);
        continue;
      }
      final out =
          await _here(t.outAccountId, t.outKey) ??
          await _bringBack(t.spaceId, t.outAccountId, t.outKey);
      final into =
          await _here(t.inAccountId, t.inKey) ??
          await _bringBack(t.spaceId, t.inAccountId, t.inKey);
      if (out != null &&
          into != null &&
          out.transferPairId == null &&
          into.transferPairId == null) {
        await DriftTransactionsRepository(_db).saveTransferPairs([
          TransferPair(out.id, into.id),
        ], evidence: t.evidence);
      }
      undone++;
    }
    final dropped =
        entries.length != kept.entries.length ||
        together.length != kept.together.length;
    if (dropped) await _save(entries, together);
    if (undone > 0) await _memory.restore();
    return undone;
  }

  /// What changing [accountId]'s owner, so that accounts count as
  /// [countsIn] says, does to own transfers, before anything moves.
  Future<BetweenOutcome> outcomeOf(
    int accountId,
    String Function(Account account) countsIn,
  ) async {
    final accounts = await _accounts();
    final kept = await _read();
    var putIn = noSideTotals;
    var paid = noSideTotals;
    var moving = noSideTotals;
    final skipPersonal = <int>{};
    final skipElsewhere = <String, Set<String>>{};

    // Where each side is now, from here or the business it went to.
    Future<(TransactionRecord, String)?> find(
      String space,
      int account,
      String key,
    ) async {
      if (await _here(account, key) case final row?) {
        return (row, personalSpaceId);
      }
      final row = await _with(space, (db) => _rowIn(db, account, key));
      if (row == null) return null;
      (skipElsewhere[space] ??= {}).add(key);
      return (row, space);
    }

    void land(
      Account outAccount,
      Account inAccount,
      List<(TransactionRecord, String)?> sides,
    ) {
      final where = _land(countsIn(outAccount), countsIn(inAccount));
      final present = sides.nonNulls.toList();
      if (present.isEmpty) return;
      final amount = present.first.$1.amountMinor;
      switch (where.lands) {
        case _Lands.putIn:
          putIn = addTotals(putIn, (count: 1, inMinor: amount, outMinor: 0));
        case _Lands.payYourself:
          paid = addTotals(paid, (count: 1, inMinor: amount, outMinor: 0));
        case _Lands.together || _Lands.personal:
          for (final (row, space) in present) {
            if (space != where.space) {
              moving = addTotals(moving, _totalsOf(row));
            }
          }
      }
    }

    for (final e in kept.entries) {
      if (e.accountId != accountId && e.personalAccountId != accountId) {
        continue;
      }
      final theirs = accounts[e.accountId];
      final ours = accounts[e.personalAccountId];
      if (theirs == null || ours == null) continue;
      if (countsIn(theirs) == e.spaceId && countsIn(ours) == personalSpaceId) {
        continue;
      }
      final mine = await _byId(e.personalId);
      if (mine != null) skipPersonal.add(mine.id);
      final business = await find(e.spaceId, e.accountId, e.key);
      final personal = mine == null ? null : (mine, personalSpaceId);
      final wasPutIn = e.kind == BetweenKind.putIn;
      land(wasPutIn ? ours : theirs, wasPutIn ? theirs : ours, [
        business,
        personal,
      ]);
    }
    for (final t in kept.together) {
      if (t.outAccountId != accountId && t.inAccountId != accountId) continue;
      final ao = accounts[t.outAccountId];
      final ai = accounts[t.inAccountId];
      if (ao == null || ai == null) continue;
      if (countsIn(ao) == t.spaceId && countsIn(ai) == t.spaceId) continue;
      land(ao, ai, [
        await find(t.spaceId, t.outAccountId, t.outKey),
        await find(t.spaceId, t.inAccountId, t.inKey),
      ]);
    }
    bool involves(TransactionRecord a, TransactionRecord b) =>
        a.accountId == accountId || b.accountId == accountId;
    for (final p in await crossing(countsIn)) {
      if (!involves(p.business, p.personal)) continue;
      final one = (count: 1, inMinor: p.business.amountMinor, outMinor: 0);
      if (p.kind == BetweenKind.putIn) {
        putIn = addTotals(putIn, one);
      } else {
        paid = addTotals(paid, one);
      }
    }
    for (final p in await sameBusiness(countsIn)) {
      if (!involves(p.out, p.into)) continue;
      moving = addTotals(
        moving,
        addTotals(_totalsOf(p.out), _totalsOf(p.into)),
      );
    }
    return BetweenOutcome(
      putIn: putIn,
      paidYourself: paid,
      moving: moving,
      skipPersonal: skipPersonal,
      skipElsewhere: skipElsewhere,
    );
  }

  Future<TransactionRecord?> _byId(int id) => (_db.select(
    _db.transactions,
  )..where((t) => t.id.equals(id))).getSingleOrNull();

  /// The payment on [accountId] in Personal with message key [key].
  Future<TransactionRecord?> _here(int accountId, String key) =>
      (_db.select(_db.transactions)
            ..where(
              (t) =>
                  t.accountId.equals(accountId) &
                  (t.dedupeKey.equals(key) | t.messageHash.equals(key)),
            )
            ..limit(1))
          .getSingleOrNull();

  /// The payment in a business [db] moved there from [accountId] in
  /// Personal, with message key [key].
  static Future<TransactionRecord?> _rowIn(
    AppDatabase db,
    int accountId,
    String key,
  ) async {
    final a = db.accounts;
    final t = db.transactions;
    final row =
        await (db.select(t).join([innerJoin(a, a.id.equalsExp(t.accountId))])
              ..where(
                a.type.equalsValue(AccountType.ownersAccount) &
                    a.linkedSpaceId.equals(personalSpaceId) &
                    a.linkedAccountId.equals(accountId) &
                    (t.dedupeKey.equals(key) | t.messageHash.equals(key)),
              )
              ..limit(1))
            .getSingleOrNull();
    return row?.readTable(t);
  }

  /// Brings the payment on [accountId] with message key [key] back to
  /// Personal from [spaceId], if it is still there.
  Future<TransactionRecord?> _bringBack(
    String spaceId,
    int accountId,
    String key,
  ) async {
    try {
      await _with(spaceId, (db) async {
        final row = await _rowIn(db, accountId, key);
        if (row == null) return;
        await DriftSpaceMoveRepository(
          db,
          open,
          sourceSpaceId: spaceId,
          nameOf: nameOf,
        ).move(row.id, personalSpaceId, routeSource: null);
      });
    } on Object {
      // The business cannot be opened (deleted): nothing to bring back.
      return null;
    }
    return _here(accountId, key);
  }

  Future<void> _setRouteSource(int id, String? routeSource) =>
      (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(routeSource: Value(routeSource)),
      );
}
