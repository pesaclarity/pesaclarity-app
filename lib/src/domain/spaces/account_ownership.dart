import '../accounts/mpesa_family.dart';
import '../accounts/mpesa_lines.dart';
import '../enums.dart';
import '../savings/savings_lines.dart';
import 'space.dart';

/// Why a transaction is in the space it is (`transactions.route_source`):
/// the person put it there, a rule they taught sent it, or who owns its
/// account or line did. The router never moves one the person placed.
const routeByUser = 'user';
const routeByRule = 'rule';
const routeByAccount = 'account';
const routeByLine = 'line';

/// What an account is, the same in every space's database, so Personal can
/// say which space owns it (D-22, D-24): an M-Pesa line, a wallet not split
/// into lines, a Pochi la Biashara, a savings product, a till, a paybill or
/// a bank account.
enum IdentityKind { line, wallet, pochi, till, paybill, product, bankAccount }

/// Whose an account is: one space's ([exclusive]), shared between Personal
/// and a business by the owner's rules ([shared]), or nobody's yet
/// ([unassigned]: its money counts in Personal until it is answered).
enum OwnerState { exclusive, shared, unassigned }

/// Who said so: the person ([user]), the accounts as they were before
/// ownership was kept ([existing]), or the app from what it read
/// ([inferred]).
enum OwnerSource { user, existing, inferred }

/// One account, as [IdentityKind] and a value: the line's id, the
/// institution, the till or paybill number, the product.
class AccountIdentity {
  const AccountIdentity(this.kind, this.value);

  final IdentityKind kind;
  final String value;

  /// How the kind is stored (`account_owners.identity_kind`).
  String get kindName => switch (kind) {
    IdentityKind.bankAccount => 'bank_account',
    _ => kind.name,
  };

  static IdentityKind? kindOf(String stored) => switch (stored) {
    'bank_account' => IdentityKind.bankAccount,
    _ => IdentityKind.values.asNameMap()[stored],
  };

  @override
  bool operator ==(Object other) =>
      other is AccountIdentity && other.kind == kind && other.value == value;

  @override
  int get hashCode => Object.hash(kind, value);

  @override
  String toString() => '$kindName:$value';
}

/// The identity of an account read from messages, from what every space's
/// database keeps of it; null for an account kept by hand (cash, one the
/// person added), which is its space's alone.
///
/// An M-Pesa line's account is the line; one not yet split into lines is
/// the wallet. A Pochi la Biashara is its line's: the old `pochi` reference
/// is line 1's (D-27), `pochi:N` line N's. A savings product is the
/// product and its line (D-31): `ziidi` for the account with no line in its
/// reference, as before, `ziidi:N` for line N's. Any other account is its institution and, when it has one, its
/// reference: a bank's as a bank account, any other as a wallet.
AccountIdentity? identityOfAccount({
  required String? institutionId,
  required String? reference,
  required String? product,
  required AccountType type,
}) {
  if (product != null && product.isNotEmpty) {
    return AccountIdentity(
      IdentityKind.product,
      savingsIdentityValue(product, reference),
    );
  }
  if (institutionId == null || institutionId.isEmpty) return null;
  if (pochiLineOf(reference) case final line?) {
    return AccountIdentity(IdentityKind.pochi, line);
  }
  if (institutionId == mpesaInstitutionId) {
    if (lineOfReference(reference) case final line?) {
      return AccountIdentity(IdentityKind.line, line);
    }
    if (reference == null || reference.isEmpty) {
      return const AccountIdentity(IdentityKind.wallet, mpesaInstitutionId);
    }
  }
  final value = reference == null || reference.isEmpty
      ? institutionId
      : '$institutionId:$reference';
  return AccountIdentity(
    type == AccountType.bank ? IdentityKind.bankAccount : IdentityKind.wallet,
    value,
  );
}

/// Who owns one account, as Personal keeps it (`account_owners`).
class AccountOwner {
  const AccountOwner({
    required this.identity,
    required this.state,
    required this.source,
    this.spaceId,
    this.confirmedAt,
    this.foundAt,
  });

  final AccountIdentity identity;
  final OwnerState state;

  /// The owning space when [state] is exclusive; the business it is shared
  /// with when shared; null when unassigned.
  final String? spaceId;
  final OwnerSource source;
  final DateTime? confirmedAt;

  /// When its owner was first kept: for one found later, when it was found.
  final DateTime? foundAt;

  /// The space whose money it is now: its own when exclusive, Personal
  /// otherwise (a shared line is read there and sorted by the rules; an
  /// unassigned account counts there until it is answered).
  String get countsIn =>
      state == OwnerState.exclusive ? spaceId! : personalSpaceId;
}

/// What one account in a space's database says of itself, for
/// [identityOfAccount].
typedef AccountFacts = ({
  String? institutionId,
  String? reference,
  String? product,
  AccountType type,
});

/// Who owned each account before ownership was kept (D-24), from what the
/// app already knew, first said first: a line where it is read, or shared
/// with the business that asks about it; the tills, paybills and Pochi
/// named on a space or a line; then every account read from messages, in
/// the space that keeps it, shared when its institution is shared with a
/// business. Nothing moves: each is where its money already is. An
/// identity said twice keeps the first.
///
/// [lines] are the M-Pesa lines as `(id, spaceId, sharedWith)`; [shared]
/// is each shared institution or line selection id with its business;
/// [channels] each line key (`mpesa` or a line selection id) with its
/// named tills and paybills (`till:N`, `paybill:N` to the space) and the
/// space its Pochi belongs to.
///
/// With [found], for accounts that appeared after the first pass, the
/// source is `inferred`, and an account found in Personal that nothing
/// names is nobody's yet ([OwnerState.unassigned], D-24): its money counts
/// in Personal, marked "Owner not confirmed", until it is answered.
List<AccountOwner> existingOwners({
  required List<(String, String, String?)> lines,
  required Map<String, String> shared,
  required Map<String, (Map<String, String>, String?)> channels,
  required List<Space> spaces,
  required Map<String, List<AccountFacts>> accountsBySpace,
  bool found = false,
}) {
  final out = <AccountIdentity, AccountOwner>{};
  final source = found ? OwnerSource.inferred : OwnerSource.existing;
  void say(
    AccountIdentity identity,
    String? sharedWith,
    String spaceId, {
    bool named = true,
  }) => out.putIfAbsent(
    identity,
    () => sharedWith != null
        ? AccountOwner(
            identity: identity,
            state: OwnerState.shared,
            spaceId: sharedWith,
            source: source,
          )
        : found && !named && spaceId == personalSpaceId
        ? AccountOwner(
            identity: identity,
            state: OwnerState.unassigned,
            source: source,
          )
        : AccountOwner(
            identity: identity,
            state: OwnerState.exclusive,
            spaceId: spaceId,
            source: source,
          ),
  );
  final known = {for (final s in spaces) s.id};
  for (final (id, spaceId, sharedWith) in lines) {
    if (!known.contains(spaceId)) continue;
    final business = sharedWith != null && known.contains(sharedWith)
        ? sharedWith
        : shared[lineSelectionId(id)];
    say(AccountIdentity(IdentityKind.line, id), business, spaceId);
  }
  for (final space in spaces) {
    for (final till in space.tills) {
      say(AccountIdentity(IdentityKind.till, till.trim()), null, space.id);
    }
    for (final paybill in space.paybills) {
      say(
        AccountIdentity(IdentityKind.paybill, paybill.trim()),
        null,
        space.id,
      );
    }
  }
  for (final MapEntry(key: line, value: (numbers, pochi)) in channels.entries) {
    for (final MapEntry(:key, value: spaceId) in numbers.entries) {
      if (!known.contains(spaceId)) continue;
      final colon = key.indexOf(':');
      if (colon < 0) continue;
      final kind = key.startsWith('paybill:')
          ? IdentityKind.paybill
          : IdentityKind.till;
      say(
        AccountIdentity(kind, key.substring(colon + 1).trim()),
        null,
        spaceId,
      );
    }
    if (pochi != null && known.contains(pochi)) {
      say(
        AccountIdentity(IdentityKind.pochi, lineOfSelection(line) ?? '1'),
        null,
        pochi,
      );
    }
  }
  for (final space in spaces) {
    if (space.pochi) {
      say(const AccountIdentity(IdentityKind.pochi, '1'), null, space.id);
    }
  }
  for (final space in spaces) {
    for (final a in accountsBySpace[space.id] ?? const <AccountFacts>[]) {
      final identity = identityOfAccount(
        institutionId: a.institutionId,
        reference: a.reference,
        product: a.product,
        type: a.type,
      );
      if (identity == null) continue;
      final line = identity.kind == IdentityKind.line
          ? lineSelectionId(identity.value)
          : null;
      final business = space.id == personalSpaceId
          ? shared[line] ?? shared[a.institutionId]
          : null;
      say(
        identity,
        business != null && known.contains(business) ? business : null,
        space.id,
        named: false,
      );
    }
  }
  return out.values.toList();
}
