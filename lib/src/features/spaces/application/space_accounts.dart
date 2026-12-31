import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/app_database.dart';
import '../../../data/database/space_databases.dart';
import '../../../data/repositories/account_owners_repository.dart';
import '../../../data/repositories/between_own_spaces.dart';
import '../../../data/repositories/route_memory.dart';
import '../../../data/repositories/space_move_journal.dart';
import '../../../data/repositories/space_move_repository.dart';
import '../../../domain/accounts/mpesa_lines.dart';
import '../../../domain/spaces/account_ownership.dart';
import '../../../domain/spaces/money_markers.dart';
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

  OwnerState get state => owner?.state ?? OwnerState.exclusive;

  /// The space it is listed under: its owner's, or the one it is read in.
  String? get spaceId => owner == null ? homeSpaceId : owner!.spaceId;

  /// Whether its payments can follow a change of owner: only those read in
  /// Personal, where every shared account is read.
  bool get movable => homeSpaceId == personalSpaceId && accountId != null;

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

/// What a change of owner moves, before it is made (R-15).
class MovePreview {
  const MovePreview({
    required this.moving,
    required this.kept,
    required this.staying,
    this.balanceMinor,
    this.putIn = MoneyTotals.none,
    this.paidYourself = MoneyTotals.none,
  });

  /// The payments that move, and their money in and out.
  final MoneyTotals moving;

  /// Payments the person placed themselves, which stay where they are.
  final int kept;

  /// Payments read in another space, which stay there: only who owns the
  /// account is kept.
  final int staying;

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
    return out.values.toList();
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

  Future<List<String>> _businesses() async => [
    for (final s in await listed())
      if (s.id != personalSpaceId) s.id,
  ];

  /// What choosing [choice] for [account] would move.
  Future<MovePreview> preview(SpaceAccount account, OwnerChoice choice) async {
    final id = account.accountId;
    final home = account.homeSpaceId;
    if (id == null || home == null) {
      return const MovePreview(moving: MoneyTotals.none, kept: 0, staying: 0);
    }
    if (!account.movable) {
      final staying = await _with(
        home,
        (db) async => (await movableOnAccounts(db, [id])).length,
      );
      return MovePreview(moving: MoneyTotals.none, kept: 0, staying: staying);
    }
    final to = choice.countsIn;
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
    // Own transfers first: they are counted as what they become (R-17),
    // and left out of the ordinary counts below.
    final outcome = await _with(
      personalSpaceId,
      (db) => _between(db).outcomeOf(id, countsIn),
    );
    var moving = MoneyTotals.of(outcome.moving);
    for (final space in await _businesses()) {
      if (space == to) continue;
      final skip = outcome.skipElsewhere[space] ?? const {};
      moving += await _with(space, (db) async {
        final ids = await routedByOwnerFrom(
          db,
          fromSpaceId: personalSpaceId,
          accountId: id,
        );
        return totalsOf(db, await withoutKeys(db, ids, skip));
      });
    }
    return _with(personalSpaceId, (db) async {
      if (to != personalSpaceId) {
        final ids = await movableOnAccounts(db, [id]);
        moving += await totalsOf(db, [
          for (final i in ids)
            if (!outcome.skipPersonal.contains(i)) i,
        ]);
      }
      return MovePreview(
        moving: moving,
        kept: await placedOn(db, id),
        staying: 0,
        balanceMinor: await lastBalanceOn(db, id),
        putIn: MoneyTotals.of(outcome.putIn),
        paidYourself: MoneyTotals.of(outcome.paidYourself),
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

  /// Makes [choice] [account]'s owner, as the person's answer, and moves
  /// its payments to where they now count. Returns the owner it had, for
  /// [undo].
  Future<AccountOwner?> apply(SpaceAccount account, OwnerChoice choice) async {
    final previous = await owners.ownerOf(account.identity);
    await owners.set(
      AccountOwner(
        identity: account.identity,
        state: choice.state,
        spaceId: choice.spaceId,
        source: OwnerSource.user,
        confirmedAt: now(),
      ),
      at: now(),
    );
    await _rules(
      account,
      sharedWith: choice.state == OwnerState.shared ? choice.spaceId : null,
      wasShared: previous?.state == OwnerState.shared,
    );
    await _placeConfirmed(account, choice.countsIn);
    return previous;
  }

  /// Moves [account]'s payments to [to] with its owner shown as not
  /// confirmed, and confirms it only once every move finished and was
  /// checked (HX-3). Cut short, it stays not confirmed and
  /// [finishPending] carries on.
  Future<void> _placeConfirmed(SpaceAccount account, String to) async {
    await owners.setPending(account.identity, pending: true);
    await _place(account, to);
    if (account.accountId case final id? when account.movable) {
      if (await _unfinishedFor(id)) return;
    }
    await owners.setPending(account.identity, pending: false);
  }

  /// Whether a move of a payment on Personal's account [accountId] into
  /// any business is not finished yet.
  Future<bool> _unfinishedFor(int accountId) async {
    for (final space in await _businesses()) {
      final waiting = await _with(space, (db) async {
        final rows = await unfinishedMoves(db);
        if (rows.isEmpty) return false;
        return _with(personalSpaceId, (personal) async {
          for (final row in rows) {
            if (row.sourceSpaceId != personalSpaceId) continue;
            final tx =
                await (personal.select(personal.transactions)
                      ..where((t) => t.id.equals(row.sourceTransactionId)))
                    .getSingleOrNull();
            if (tx == null || tx.accountId == accountId) return true;
          }
          return false;
        });
      });
      if (waiting) return true;
    }
    return false;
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
        owner?.countsIn ?? account.homeSpaceId ?? personalSpaceId,
      );
    }
  }

  /// Puts back [previous], the owner [apply] replaced with [choice], and
  /// moves the payments back to where they counted.
  Future<void> undo(
    SpaceAccount account,
    OwnerChoice choice,
    AccountOwner? previous,
  ) async {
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
      await _placeConfirmed(account, previous.countsIn);
    } else {
      await _place(account, account.homeSpaceId ?? personalSpaceId);
    }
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

  /// Moves [account]'s payments to [to]: those an owner sent to another
  /// space come back first, then every one that may move goes on to [to].
  /// What the person placed stays.
  Future<void> _place(SpaceAccount account, String to) async {
    final id = account.accountId;
    if (!account.movable || id == null) return;
    for (final space in await _businesses()) {
      if (space == to) continue;
      await _with(space, (db) async {
        final ids = await routedByOwnerFrom(
          db,
          fromSpaceId: personalSpaceId,
          accountId: id,
        );
        if (ids.isEmpty) return;
        await DriftSpaceMoveRepository(
          db,
          open,
          sourceSpaceId: space,
          nameOf: nameOf,
        ).moveMany(ids, personalSpaceId, routeSource: null);
      });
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
          await DriftSpaceMoveRepository(
            db,
            open,
            nameOf: nameOf,
          ).moveMany(ids, to, routeSource: routeByAccount);
        }
      }
      // Then every own transfer that now crosses owners (R-17), or lies
      // within one business.
      await between.infer(countsIn);
      await between.keepTogether(countsIn);
      // What came back gets the answer it had before it moved.
      await memory.restore();
    });
  }
}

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
      if (a.state == OwnerState.unassigned && a.movable) a,
  ];
});
