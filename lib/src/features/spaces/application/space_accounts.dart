import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/space_databases.dart';
import '../../../data/repositories/account_owners_repository.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/between_own_spaces.dart';
import '../../../data/repositories/route_memory.dart';
import '../../../data/repositories/space_move_repository.dart';
import '../../../domain/accounts/mpesa_lines.dart';
import '../../../domain/spaces/account_ownership.dart';
import '../../../domain/spaces/money_markers.dart';
import '../../../domain/spaces/move_outcome.dart';
import '../../../domain/spaces/space.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../accounts/application/mpesa_lines_providers.dart';
import '../data/space_queries.dart';
import 'ownership_providers.dart';
import 'routing_providers.dart';
import 'spaces_providers.dart';

/// One account on Space accounts (D-22): what it is, where it is read and
/// whose it is.
class SpaceAccount {
  const SpaceAccount({
    required this.identity,
    required this.name,
    required this.currency,
    this.detail,
    this.number,
    this.homeSpaceId,
    this.accountId,
    this.owner,
    this.paymentsIn = MoneyTotals.none,
    this.followsOwner = true,
    this.moving,
  });

  final AccountIdentity identity;
  final String name;
  final String currency;

  /// The line's number, "Bank", when it was found.
  final String? detail;

  /// The number of the line it is on, masked: "0712 ••• 678".
  final String? number;

  /// The space whose database keeps the account, and its id there; null
  /// for a till or paybill, which is no account of its own.
  final String? homeSpaceId;
  final int? accountId;

  /// Null when nothing was kept: its own space's, as it always was.
  final AccountOwner? owner;

  /// For one nobody owns yet: the money that came in on it.
  final MoneyTotals paymentsIn;

  /// Whether its payments are where its owner says they count: always for
  /// one Personal keeps; for one another space keeps, once an owner change
  /// made here moved them (HX-4). Before, a change of owner there kept its
  /// payments in its own space, and they stay there until the next change.
  final bool followsOwner;

  /// While a change of owner is not confirmed (HX-3): how many of its
  /// payments have moved, of all that move.
  final ({int done, int total})? moving;

  OwnerState get state => owner?.state ?? OwnerState.exclusive;

  /// The space it is listed under: its owner's, or the one it is read in.
  String? get spaceId => owner == null ? homeSpaceId : owner!.spaceId;

  /// Whether its payments can follow a change of owner: any account a
  /// space keeps, from that space (HX-4).
  bool get movable => homeSpaceId != null && accountId != null;

  /// Whether it can be shared by the owner's rules: a line or an
  /// institution's account, which the rules name.
  String? get ruleKey => switch (identity.kind) {
    IdentityKind.line => lineSelectionId(identity.value),
    IdentityKind.wallet ||
    IdentityKind.bankAccount => identity.value.split(':')[0],
    _ => null,
  };
}

/// Where the person says an account's money goes, on the Space sheet.
class OwnerChoice {
  const OwnerChoice._(this.state, this.spaceId);

  const OwnerChoice.space(String spaceId)
    : this._(OwnerState.exclusive, spaceId);
  const OwnerChoice.shared(String businessId)
    : this._(OwnerState.shared, businessId);
  const OwnerChoice.noSpace() : this._(OwnerState.unassigned, null);

  final OwnerState state;
  final String? spaceId;

  /// The space its money counts in once chosen.
  String get countsIn =>
      state == OwnerState.exclusive ? spaceId! : personalSpaceId;

  static OwnerChoice of(SpaceAccount account) => switch (account.state) {
    OwnerState.exclusive => OwnerChoice.space(account.spaceId!),
    OwnerState.shared => OwnerChoice.shared(account.spaceId!),
    OwnerState.unassigned => const OwnerChoice.noSpace(),
  };

  @override
  bool operator ==(Object other) =>
      other is OwnerChoice && other.state == state && other.spaceId == spaceId;

  @override
  int get hashCode => Object.hash(state, spaceId);
}

/// Where [account]'s payments go when its owner is [state] and it counts
/// in [countsIn]. One a business keeps stays there when Shared or with no
/// space yet: only a business of its own, or Personal chosen as its own,
/// moves them (the owner's decision on HX-4).
String paymentsGoTo(SpaceAccount account, OwnerState state, String countsIn) {
  final home = account.homeSpaceId;
  if (home != null &&
      home != personalSpaceId &&
      state != OwnerState.exclusive) {
    return home;
  }
  return countsIn;
}

/// What a change of owner moves, before it is made (R-15).
class MovePreview {
  const MovePreview({
    required this.moving,
    required this.kept,
    this.balanceMinor,
    this.putIn = MoneyTotals.none,
    this.paidYourself = MoneyTotals.none,
    this.held = const [],
    this.needsCategory = const [],
    this.noCategoryIn = 0,
  });

  /// The payments that move, and their money in and out. Those [held]
  /// are not among them.
  final MoneyTotals moving;

  /// Why each payment that stays where it is is held ([MoveBreakdown]).
  final List<String> held;

  /// The names of moving payments' categories that are not where they go,
  /// one for each payment.
  final List<String> needsCategory;

  /// Money in that arrives with no category, to wait for review.
  final int noCategoryIn;

  /// Payments the person placed themselves, which stay where they are.
  final int kept;

  /// The last balance a message printed on the account.
  final int? balanceMinor;

  /// Own transfers that become money between spaces (R-17): sends from
  /// Personal into the business as Put money in, and from the business to
  /// Personal as Pay yourself, as [MoneyTotals.inMinor].
  final MoneyTotals putIn;
  final MoneyTotals paidYourself;

  /// Every transaction the change moves.
  int get total => moving.count + putIn.count + paidYourself.count;
}

/// Lists every account with its owner, previews a change of owner, makes
/// it and undoes it. Only Personal keeps owners.
class SpaceAccounts {
  SpaceAccounts({
    required this.owners,
    required this.listed,
    required this.open,
    required this.nameOf,
    required this.shareLine,
    required this.now,
  });

  final AccountOwnersRepository owners;
  final Future<List<Space>> Function() listed;
  final Future<(AppDatabase, bool)> Function(String spaceId) open;
  final Future<String> Function(String spaceId) nameOf;

  /// Shares a line or institution with a business by the rules, or stops
  /// with null.
  final Future<void> Function(String key, String? businessId) shareLine;
  final DateTime Function() now;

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

  /// Every account read from messages, in every space, Personal first, and
  /// each till and paybill named; one per identity.
  Future<List<SpaceAccount>> list(MpesaLines lines) async {
    final owned = await owners.all();
    final following = await _following();
    final out = <AccountIdentity, SpaceAccount>{};
    String? lineNumber(String id) {
      final line = lines.lines.where((l) => l.id == id).firstOrNull;
      return line?.maskedNumber ?? line?.label;
    }

    for (final space in await listed()) {
      try {
        await _with(space.id, (db) async {
          for (final a in await db.select(db.accounts).get()) {
            final identity = identityOfRow(a);
            if (identity == null || out.containsKey(identity)) continue;
            final owner = owned[identity];
            final unassigned = owner?.state == OwnerState.unassigned;
            final found = owner?.foundAt;
            out[identity] = SpaceAccount(
              identity: identity,
              name: a.name,
              currency: a.currency,
              detail: _detail(
                identity,
                lineNumber,
                found: unassigned && found != null
                    ? dayLabel(CalendarDate.local(found), thisYear: now().year)
                    : null,
              ),
              number: _number(identity, lineNumber),
              homeSpaceId: space.id,
              accountId: a.id,
              owner: owner,
              paymentsIn: unassigned
                  ? await inflowsOn(db, a.id)
                  : MoneyTotals.none,
              followsOwner:
                  space.id == personalSpaceId || following.contains(identity),
            );
          }
        });
      } on Object catch (error) {
        if (kDebugMode) {
          debugPrint('Reading ${space.id} accounts failed: $error');
        }
      }
    }
    for (final MapEntry(key: identity, value: owner) in owned.entries) {
      if (out.containsKey(identity)) continue;
      final kind = identity.kind;
      if (kind != IdentityKind.till && kind != IdentityKind.paybill) continue;
      out[identity] = SpaceAccount(
        identity: identity,
        name:
            '${kind == IdentityKind.till ? 'Till' : 'Paybill'} '
            '${maskTill(identity.value)}',
        currency: 'KES',
        owner: owner,
      );
    }
    final pending = await owners.pending();
    if (pending.isNotEmpty) {
      final totals = await _movingTotals();
      for (final identity in pending) {
        final a = out[identity];
        if (a == null) continue;
        final (home, id) = (a.homeSpaceId, a.accountId);
        final start = totals[identity];
        var moving = (done: 0, total: 0);
        if (home != null && id != null && start != null) {
          final left = await _left(home, id, start.to);
          final total = start.total < left ? left : start.total;
          moving = (done: total - left, total: total);
        }
        out[identity] = SpaceAccount(
          identity: a.identity,
          name: a.name,
          currency: a.currency,
          detail: a.detail,
          number: a.number,
          homeSpaceId: a.homeSpaceId,
          accountId: a.accountId,
          owner: a.owner,
          paymentsIn: a.paymentsIn,
          followsOwner: a.followsOwner,
          moving: moving,
        );
      }
    }
    return out.values.toList();
  }

  /// How many of [home]'s account [accountId]'s payments are still to move
  /// for it to count in [to]: those placed in another space by their owner,
  /// and, unless [to] keeps it, those [home] keeps that are not held.
  Future<int> _left(String home, int accountId, String to) async {
    var left = 0;
    for (final space in await _others(home)) {
      if (space == to) continue;
      left += await _with(space, (db) async {
        final ids = await routedByOwnerFrom(
          db,
          fromSpaceId: home,
          accountId: accountId,
        );
        return ids.length;
      });
    }
    if (to != home) {
      left += await _with(home, (db) async {
        final ids = await movableOnAccounts(db, [accountId]);
        return (await breakdownOf(db, ids, const {})).moving.length;
      });
    }
    return left;
  }

  /// Each change of owner not confirmed yet, with where its payments go and
  /// how many moved or were still to move when it started.
  Future<Map<AccountIdentity, ({String to, int total})>> _movingTotals() =>
      _with(personalSpaceId, (db) async {
        final raw = (await DriftAppSettingsRepository(db)
            .readJson(movingKey))?['accounts'];
        return {
          if (raw is List)
            for (final entry in raw)
              if (entry is Map)
                if ((entry['kind'], entry['value'], entry['to'], entry['total'])
                    case (
                      final String kind,
                      final String value,
                      final String to,
                      final int total,
                    ))
                  if (AccountIdentity.kindOf(kind) case final k?)
                    AccountIdentity(k, value): (to: to, total: total),
        };
      });

  /// Keeps [identity]'s move to [to] with its [total], or, with none,
  /// forgets it.
  Future<void> _setMoving(
    AccountIdentity identity, {
    ({String to, int total})? start,
  }) async {
    final all = await _movingTotals();
    if (start == null) {
      if (all.remove(identity) == null) return;
    } else {
      all[identity] = start;
    }
    await _with(personalSpaceId, (db) async {
      await DriftAppSettingsRepository(db).writeJson(movingKey, {
        'accounts': [
          for (final MapEntry(key: i, value: m) in all.entries)
            {
              'kind': i.kindName,
              'value': i.value,
              'to': m.to,
              'total': m.total,
            },
        ],
      });
    });
  }

  static String? _number(
    AccountIdentity identity,
    String? Function(String id) lineNumber,
  ) => switch (identity.kind) {
    IdentityKind.line || IdentityKind.pochi => lineNumber(identity.value),
    _ => null,
  };

  static String? _detail(
    AccountIdentity identity,
    String? Function(String id) lineNumber, {
    String? found,
  }) {
    final base =
        _number(identity, lineNumber) ??
        switch (identity.kind) {
          IdentityKind.bankAccount => 'Bank',
          IdentityKind.product => 'Savings',
          _ => null,
        };
    if (found == null) return base;
    return [?base, 'found $found'].join(' · ');
  }

  /// Every space on the list but [home], in order.
  Future<List<String>> _others(String home) async => [
    for (final s in await listed())
      if (s.id != home) s.id,
  ];

  /// What choosing [choice] for [account] would move, counted in the
  /// database of the space that keeps the account (HX-4).
  Future<MovePreview> preview(SpaceAccount account, OwnerChoice choice) async {
    final id = account.accountId;
    final home = account.homeSpaceId;
    if (id == null || home == null) {
      return const MovePreview(moving: MoneyTotals.none, kept: 0);
    }
    final to = paymentsGoTo(account, choice.state, choice.countsIn);
    // Own transfers first: they are counted as what they become (R-17),
    // and left out of the ordinary counts below. Only Personal works them
    // out.
    var outcome = const BetweenOutcome();
    if (home == personalSpaceId) {
      final owned = {
        ...await owners.all(),
        account.identity: AccountOwner(
          identity: account.identity,
          state: choice.state,
          spaceId: choice.spaceId,
          source: OwnerSource.user,
        ),
      };
      final countsIn = await _countsIn(owned);
      outcome = await _with(
        personalSpaceId,
        (db) => _between(db).outcomeOf(id, countsIn),
      );
    }
    var moving = MoneyTotals.of(outcome.moving);
    // How the payments arrive where they go, and those held where they
    // are, which the move leaves (the Move preview).
    final keysThere = await _with(to, categoryKeys);
    var breakdown = MoveBreakdown.none;
    for (final space in await _others(home)) {
      if (space == to) continue;
      final skip = outcome.skipElsewhere[space] ?? const {};
      final (totals, b) = await _with(space, (db) async {
        final ids = await routedByOwnerFrom(
          db,
          fromSpaceId: home,
          accountId: id,
        );
        final b = await breakdownOf(
          db,
          await withoutKeys(db, ids, skip),
          keysThere,
        );
        return (await totalsOf(db, b.moving), b);
      });
      moving += totals;
      breakdown += b;
    }
    return _with(home, (db) async {
      if (to != home) {
        final ids = await movableOnAccounts(db, [id]);
        final b = await breakdownOf(db, [
          for (final i in ids)
            if (!outcome.skipPersonal.contains(i)) i,
        ], keysThere);
        moving += await totalsOf(db, b.moving);
        breakdown += b;
      }
      return MovePreview(
        moving: moving,
        kept: await placedOn(db, id),
        balanceMinor: await lastBalanceOn(db, id),
        putIn: MoneyTotals.of(outcome.putIn),
        paidYourself: MoneyTotals.of(outcome.paidYourself),
        held: breakdown.held,
        needsCategory: breakdown.needsCategory,
        noCategoryIn: breakdown.noCategoryIn,
      );
    });
  }

  BetweenOwnSpaces _between(AppDatabase personal) =>
      BetweenOwnSpaces(personal, open: open, nameOf: nameOf);

  /// Where each account counts by [owned] (by default, the owners kept).
  Future<String Function(Account)> _countsIn([
    Map<AccountIdentity, AccountOwner>? owned,
  ]) async {
    final o = owned ?? await owners.all();
    final ids = {for (final s in await listed()) s.id};
    return (Account a) => countsInOf(a, o, ids);
  }

  /// The identities of accounts another space keeps whose payments follow
  /// their owner ([SpaceAccount.followsOwner]), kept in Personal (HX-4).
  Future<Set<AccountIdentity>> _following() =>
      _with(personalSpaceId, (db) async {
        final raw = (await DriftAppSettingsRepository(db)
            .readJson(followingOwnerKey))?['accounts'];
        return {
          if (raw is List)
            for (final entry in raw)
              if (entry is Map)
                if ((entry['kind'], entry['value']) case (
                  final String kind,
                  final String value,
                ))
                  if (AccountIdentity.kindOf(kind) case final k?)
                    AccountIdentity(k, value),
        };
      });

  /// Says whether [identity]'s payments follow its owner.
  Future<void> _setFollowing(
    AccountIdentity identity, {
    required bool on,
  }) async {
    final following = await _following();
    if (on ? !following.add(identity) : !following.remove(identity)) return;
    await _with(personalSpaceId, (db) async {
      await DriftAppSettingsRepository(db).writeJson(followingOwnerKey, {
        'accounts': [
          for (final i in following) {'kind': i.kindName, 'value': i.value},
        ],
      });
    });
  }

  /// Where [account]'s payments go when its owner is [state] and says it
  /// [countsIn]: as [paymentsGoTo], or, for one another space keeps whose
  /// payments do not follow its owner, that space.
  static String _target(
    SpaceAccount account,
    OwnerState state,
    String countsIn,
  ) => account.followsOwner
      ? paymentsGoTo(account, state, countsIn)
      : account.homeSpaceId ?? personalSpaceId;

  /// Makes [choice] [account]'s owner, as the person's answer, and moves
  /// its payments to where they now count, from the space that keeps the
  /// account (HX-4). Returns the owner it had, for [undo].
  Future<AccountOwner?> apply(SpaceAccount account, OwnerChoice choice) async =>
      (await change(account, choice)).previous;

  /// [apply], saying how its moves turned out (D-41).
  Future<OwnerChange> change(SpaceAccount account, OwnerChoice choice) async {
    final previous = await owners.ownerOf(account.identity);
    // Kept not confirmed in the same write (D-41): a cut before its
    // payments move leaves it not confirmed, and the next start finishes.
    await owners.set(
      AccountOwner(
        identity: account.identity,
        state: choice.state,
        spaceId: choice.spaceId,
        source: OwnerSource.user,
        confirmedAt: now(),
      ),
      at: now(),
      pending: true,
    );
    // From now on its payments follow its owner, wherever it is kept.
    if (account.movable && account.homeSpaceId != personalSpaceId) {
      await _setFollowing(account.identity, on: true);
    }
    await _rules(
      account,
      sharedWith: choice.state == OwnerState.shared ? choice.spaceId : null,
      wasShared: previous?.state == OwnerState.shared,
    );
    final outcomes = await _placeConfirmed(
      account,
      paymentsGoTo(account, choice.state, choice.countsIn),
    );
    return OwnerChange(previous, outcomes);
  }

  /// Moves [account]'s payments to [to] with its owner shown as not
  /// confirmed, and confirms it only once every move finished and was
  /// checked (HX-3). Cut short, it stays not confirmed and
  /// [finishPending] carries on.
  Future<Map<MoveOutcome, int>> _placeConfirmed(
    SpaceAccount account,
    String to,
  ) async {
    await owners.setPending(account.identity, pending: true);
    final (home, id) = (account.homeSpaceId, account.accountId);
    if (home != null && id != null) {
      // Counted once, at the start: carried on after a stop, it keeps the
      // count it started with.
      final started = (await _movingTotals())[account.identity];
      if (started?.to != to) {
        await _setMoving(
          account.identity,
          start: (to: to, total: await _left(home, id, to)),
        );
      }
    }
    final outcomes = await _place(account, to);
    // Confirmed only when nothing this pass moved is left part way and no
    // earlier move of its payments, either way, is open (D-41): a move
    // still `copied`, or `failed` and not settled by the person.
    if ((outcomes[MoveOutcome.waiting] ?? 0) > 0 ||
        (outcomes[MoveOutcome.stopped] ?? 0) > 0) {
      return outcomes;
    }
    if (home != null && id != null && await _unfinishedFor(home, id)) {
      return outcomes;
    }
    await owners.setPending(account.identity, pending: false);
    await _setMoving(account.identity);
    return outcomes;
  }

  /// Whether a move of a payment on [home]'s account [accountId] is not
  /// finished (D-41): one into any other space, or one coming back into
  /// [home] onto that account, still `copied` or `failed` and not settled.
  /// A move whose original or copy can no longer be told apart counts as
  /// open: confirming on a doubt would hide it.
  Future<bool> _unfinishedFor(String home, int accountId) async {
    bool open(SpaceMoveRow row) =>
        row.state == 'copied' ||
        (row.state == 'failed' && row.resolution == null);
    for (final space in await _others(home)) {
      final waiting = await _with(space, (db) async {
        final rows = [
          for (final row in await db.select(db.spaceMoves).get())
            if (row.sourceSpaceId == home && open(row)) row,
        ];
        if (rows.isEmpty) return false;
        return _with(home, (source) async {
          for (final row in rows) {
            final tx =
                await (source.select(source.transactions)
                      ..where((t) => t.id.equals(row.sourceTransactionId)))
                    .getSingleOrNull();
            if (tx == null || tx.accountId == accountId) return true;
          }
          return false;
        });
      });
      if (waiting) return true;
    }
    // Coming back into [home]: the copy there is on the account itself.
    return _with(home, (db) async {
      for (final row in await db.select(db.spaceMoves).get()) {
        if (!open(row)) continue;
        final copyId = row.targetTransactionId;
        if (copyId == null) return true;
        final copy = await (db.select(
          db.transactions,
        )..where((t) => t.id.equals(copyId))).getSingleOrNull();
        if (copy == null || copy.accountId == accountId) return true;
      }
      return false;
    });
  }

  /// Carries on with every owner change cut short (HX-3): its payments move
  /// again (nothing moves twice) and it is confirmed once they all have.
  Future<void> finishPending(MpesaLines lines) async {
    final pending = await owners.pending();
    if (pending.isEmpty) return;
    for (final account in await list(lines)) {
      if (!pending.contains(account.identity)) continue;
      final owner = account.owner;
      await _placeConfirmed(
        account,
        owner == null
            ? account.homeSpaceId ?? personalSpaceId
            : _target(account, owner.state, owner.countsIn),
      );
    }
  }

  /// Moves what arrived since on each account another space keeps whose
  /// payments follow its owner to where that owner says it counts (HX-4),
  /// as Personal's own are on each import: only those kept in [from] when
  /// given. Personal's accounts are left to the router.
  Future<void> followOwners(MpesaLines lines, {String? from}) async {
    if ((await _following()).isEmpty) return;
    for (final account in await list(lines)) {
      final home = account.homeSpaceId;
      final owner = account.owner;
      if (home == null || home == personalSpaceId || owner == null) continue;
      if (from != null && home != from) continue;
      if (!account.followsOwner) continue;
      final to = paymentsGoTo(account, owner.state, owner.countsIn);
      if (to == home) continue;
      await _place(account, to);
    }
  }

  /// Puts back [previous], the owner [apply] replaced with [choice], and
  /// moves the payments back to where they counted: for one another space
  /// keeps whose payments did not follow its owner before, back to that
  /// space.
  Future<void> undo(
    SpaceAccount account,
    OwnerChoice choice,
    AccountOwner? previous,
  ) => undoChange(account, choice, previous);

  /// [undo], returning how its moves turned out (D-41).
  Future<Map<MoveOutcome, int>> undoChange(
    SpaceAccount account,
    OwnerChoice choice,
    AccountOwner? previous,
  ) async {
    // Before anything moves, so a start after a cut puts them where they
    // were.
    if (!account.followsOwner) {
      await _setFollowing(account.identity, on: false);
    }
    if (previous == null) {
      await owners.forget(account.identity);
    } else {
      await owners.set(previous, at: previous.foundAt ?? now());
    }
    await _rules(
      account,
      sharedWith: previous?.state == OwnerState.shared
          ? previous!.spaceId
          : null,
      wasShared: choice.state == OwnerState.shared,
    );
    if (previous != null) {
      return _placeConfirmed(
        account,
        _target(account, previous.state, previous.countsIn),
      );
    }
    // With no owner to keep as not confirmed, a cut here is not carried on
    // by itself: what moved stays where it is, and the count started for
    // the change goes (D-41, limitation L-3).
    final outcomes = await _place(
      account,
      account.homeSpaceId ?? personalSpaceId,
    );
    await _setMoving(account.identity);
    return outcomes;
  }

  Future<void> _rules(
    SpaceAccount account, {
    required String? sharedWith,
    required bool wasShared,
  }) async {
    final key = account.ruleKey;
    if (key == null) return;
    if (sharedWith != null) {
      await shareLine(key, sharedWith);
    } else if (wasShared) {
      await shareLine(key, null);
    }
  }

  /// Moves [account]'s payments to [to], from the space that keeps the
  /// account (HX-4): those an owner sent to another space come back there
  /// first, then every one that may move goes on to [to]. What the person
  /// placed stays.
  ///
  /// Returns how its moves turned out, by outcome (D-41).
  Future<Map<MoveOutcome, int>> _place(SpaceAccount account, String to) async {
    final outcomes = <MoveOutcome, int>{};
    void add(Map<MoveOutcome, int> more) {
      for (final MapEntry(:key, :value) in more.entries) {
        outcomes.update(key, (n) => n + value, ifAbsent: () => value);
      }
    }

    final id = account.accountId;
    final home = account.homeSpaceId;
    if (id == null || home == null) return outcomes;
    for (final space in await _others(home)) {
      if (space == to) continue;
      await _with(space, (db) async {
        final ids = await routedByOwnerFrom(
          db,
          fromSpaceId: home,
          accountId: id,
        );
        if (ids.isEmpty) return;
        add(
          await DriftSpaceMoveRepository(
            db,
            open,
            sourceSpaceId: space,
            nameOf: nameOf,
          ).moveMany(ids, home, routeSource: null),
        );
      });
    }
    if (home != personalSpaceId) {
      await _with(home, (db) async {
        final memory = RouteMemory(db);
        if (to != home) {
          final ids = await movableOnAccounts(db, [id]);
          if (ids.isNotEmpty) {
            await memory.remember(ids);
            add(
              await DriftSpaceMoveRepository(
                db,
                open,
                sourceSpaceId: home,
                nameOf: nameOf,
              ).moveMany(ids, to, routeSource: routeByAccount),
            );
          }
        }
        // What came back gets the answer it had before it moved.
        await memory.restore();
      });
      return outcomes;
    }
    final countsIn = await _countsIn();
    await _with(personalSpaceId, (db) async {
      final between = _between(db);
      final memory = RouteMemory(db);
      // Own transfers moved before go back to the transfer they were, so
      // none is moved as an ordinary payment.
      await between.undoStale(countsIn);
      if (to != personalSpaceId) {
        final ids = await movableOnAccounts(db, [id]);
        if (ids.isNotEmpty) {
          await memory.remember(ids);
          add(
            await DriftSpaceMoveRepository(
              db,
              open,
              nameOf: nameOf,
            ).moveMany(ids, to, routeSource: routeByAccount),
          );
        }
      }
      // Then every own transfer that now crosses owners (R-17), or lies
      // within one business.
      await between.infer(countsIn);
      await between.keepTogether(countsIn);
      // What came back gets the answer it had before it moved.
      await memory.restore();
    });
    return outcomes;
  }
}

/// Where Personal keeps the accounts another space keeps whose payments
/// follow their owner (HX-4): `{"accounts": [{"kind", "value"}]}`.
const followingOwnerKey = 'ownership.followingOwner';

/// Where Personal keeps each change of owner not confirmed yet (HX-3):
/// `{"accounts": [{"kind", "value", "to", "total"}]}`, for "Moving 12 of
/// 40 transactions".
const movingKey = 'ownership.moving';

final spaceAccountsServiceProvider = Provider<SpaceAccounts>((ref) {
  final spaces = ref.watch(spaceDatabasesProvider);
  return SpaceAccounts(
    owners: ref.watch(accountOwnersRepositoryProvider),
    listed: spaces.listed,
    open: spaces.open,
    nameOf: spaces.nameOf,
    shareLine: (key, businessId) =>
        ref.read(routingRulesProvider.notifier).shareLine(key, businessId),
    now: ref.watch(clockProvider),
  );
});

/// Every account and its owner, for Space accounts.
final spaceAccountsProvider = FutureProvider<List<SpaceAccount>>((ref) async {
  ref.watch(accountOwnersProvider);
  return ref
      .watch(spaceAccountsServiceProvider)
      .list(await ref.watch(mpesaLinesProvider.future));
});

/// Accounts found in Personal that nobody owns yet: Not yet sorted.
final unsortedAccountsProvider = FutureProvider<List<SpaceAccount>>((
  ref,
) async {
  if (ref.watch(activeSpaceProvider).id != personalSpaceId) return const [];
  // Every space is opened only when an account waits for a space.
  final owners = await ref.watch(accountOwnersProvider.future);
  if (!owners.values.any((o) => o.state == OwnerState.unassigned)) {
    return const [];
  }
  final all = await ref.watch(spaceAccountsProvider.future);
  return [
    for (final a in all)
      if (a.state == OwnerState.unassigned &&
          a.movable &&
          a.homeSpaceId == personalSpaceId)
        a,
  ];
});

/// How an owner change turned out (D-41): the owner it replaced, for Undo,
/// and its moves by outcome.
class OwnerChange {
  const OwnerChange(this.previous, this.outcomes);

  final AccountOwner? previous;
  final Map<MoveOutcome, int> outcomes;

  int get moved => outcomes[MoveOutcome.moved] ?? 0;

  /// Moves left part way (finished on the next start) or stopped for the
  /// person: while any is, the owner stays not confirmed.
  int get open =>
      (outcomes[MoveOutcome.waiting] ?? 0) +
      (outcomes[MoveOutcome.stopped] ?? 0);
}

/// The moves between spaces that stopped and wait for the person (D-41),
/// for Moves to check on Space accounts.
final stoppedMovesProvider = FutureProvider<List<StoppedMove>>((ref) async {
  ref.watch(accountOwnersProvider);
  final spaces = ref.watch(spaceDatabasesProvider);
  final ids = [for (final space in await spaces.listed()) space.id];
  return ref.watch(spaceMoveRecoveryProvider).stopped(ids);
});

/// Finishes, lists and settles moves between spaces across every space's
/// database (D-41).
final spaceMoveRecoveryProvider = Provider<SpaceMoveRecovery>((ref) {
  final spaces = ref.watch(spaceDatabasesProvider);
  return SpaceMoveRecovery(spaces.open, nameOf: spaces.nameOf);
});

/// Settles stopped [move] as the person chose (D-41); says whether it was.
Future<bool> settleStoppedMove(
  ProviderContainer container,
  StoppedMove move,
  MoveSettlement settlement,
) {
  return container.read(spaceMoveRecoveryProvider).settle(move, settlement);
}
