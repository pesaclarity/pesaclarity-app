import 'package:drift/drift.dart';

import '../../domain/spaces/account_ownership.dart';
import '../database/app_database.dart';

/// [account]'s identity ([identityOfAccount]).
AccountIdentity? identityOfRow(Account account) => identityOfAccount(
  institutionId: account.institutionId,
  reference: account.reference,
  product: account.product,
  type: account.type,
);

/// What [account] says of itself, for [existingOwners].
AccountFacts factsOfRow(Account account) => (
  institutionId: account.institutionId,
  reference: account.reference,
  product: account.product,
  type: account.type,
);

/// Which space owns each account (D-22, D-24), kept in Personal's database
/// only: one row per identity, the same for every space.
class AccountOwnersRepository {
  AccountOwnersRepository(this._db);

  final AppDatabase _db;

  /// Every owner kept, by identity.
  Stream<Map<AccountIdentity, AccountOwner>> watch() =>
      _db.select(_db.accountOwners).watch().map(_byIdentity);

  /// Every owner kept, by identity.
  Future<Map<AccountIdentity, AccountOwner>> all() async =>
      _byIdentity(await _db.select(_db.accountOwners).get());

  /// The owner of [identity], or null when none is kept.
  Future<AccountOwner?> ownerOf(AccountIdentity identity) async {
    final row =
        await (_db.select(_db.accountOwners)..where(
              (o) =>
                  o.identityKind.equals(identity.kindName) &
                  o.identityValue.equals(identity.value),
            ))
            .getSingleOrNull();
    return row == null ? null : _toOwner(row);
  }

  /// Keeps [owner] unless an owner of its identity is already kept: what
  /// the person or an earlier pass said stands. Returns whether it was
  /// kept.
  Future<bool> keepIfNew(AccountOwner owner, {required DateTime at}) async =>
      await _db
          .into(_db.accountOwners)
          .insert(_companion(owner, at), mode: InsertMode.insertOrIgnore) >
      0;

  /// Keeps [owner] in place of whatever was kept for its identity. With
  /// [pending], its placement is written in the same statement ([setPending]):
  /// an owner whose payments must still move is never, even for a moment,
  /// kept as confirmed (D-41).
  Future<void> set(AccountOwner owner, {required DateTime at, bool? pending}) =>
      _db
          .into(_db.accountOwners)
          .insert(
            pending == null
                ? _companion(owner, at)
                : _companion(
                    owner,
                    at,
                  ).copyWith(placement: Value(pending ? 'pending' : 'placed')),
            onConflict: DoUpdate(
              (_) => AccountOwnersCompanion(
                state: Value(owner.state.name),
                spaceId: Value(owner.spaceId),
                source: Value(owner.source.name),
                confirmedAt: Value(owner.confirmedAt),
                placement: pending == null
                    ? const Value.absent()
                    : Value(pending ? 'pending' : 'placed'),
              ),
              target: [
                _db.accountOwners.identityKind,
                _db.accountOwners.identityValue,
              ],
            ),
          );

  /// Marks [identity]'s owner as not confirmed until its payments have
  /// moved ([pending] true), or confirmed (D-29, HX-3).
  Future<void> setPending(AccountIdentity identity, {required bool pending}) =>
      (_db.update(_db.accountOwners)..where(
            (o) =>
                o.identityKind.equals(identity.kindName) &
                o.identityValue.equals(identity.value),
          ))
          .write(
            AccountOwnersCompanion(
              placement: Value(pending ? 'pending' : 'placed'),
            ),
          );

  /// The identities whose owner changed and whose payments have not all
  /// moved yet: shown as not confirmed, finished on the next start.
  Future<Set<AccountIdentity>> pending() async {
    final rows = await (_db.select(
      _db.accountOwners,
    )..where((o) => o.placement.equals('pending'))).get();
    return {
      for (final r in rows)
        if (AccountIdentity.kindOf(r.identityKind) case final kind?)
          AccountIdentity(kind, r.identityValue),
    };
  }

  /// Forgets the owner of [identity], as an Undo of the first one kept.
  Future<void> forget(AccountIdentity identity) =>
      (_db.delete(_db.accountOwners)..where(
            (o) =>
                o.identityKind.equals(identity.kindName) &
                o.identityValue.equals(identity.value),
          ))
          .go();

  AccountOwnersCompanion _companion(AccountOwner owner, DateTime at) =>
      AccountOwnersCompanion.insert(
        identityKind: owner.identity.kindName,
        identityValue: owner.identity.value,
        state: owner.state.name,
        spaceId: Value(owner.spaceId),
        source: owner.source.name,
        confirmedAt: Value(owner.confirmedAt),
        createdAt: at,
      );

  static Map<AccountIdentity, AccountOwner> _byIdentity(
    List<AccountOwnerRow> rows,
  ) {
    final owners = [for (final r in rows) ?_toOwner(r)];
    return {for (final o in owners) o.identity: o};
  }

  static AccountOwner? _toOwner(AccountOwnerRow r) {
    final kind = AccountIdentity.kindOf(r.identityKind);
    final state = OwnerState.values.asNameMap()[r.state];
    final source = OwnerSource.values.asNameMap()[r.source];
    if (kind == null || state == null || source == null) return null;
    return AccountOwner(
      identity: AccountIdentity(kind, r.identityValue),
      state: state,
      spaceId: r.spaceId,
      source: source,
      confirmedAt: r.confirmedAt,
      foundAt: r.createdAt,
    );
  }
}
