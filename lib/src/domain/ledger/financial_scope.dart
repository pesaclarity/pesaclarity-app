import '../../core/money/money.dart';
import '../enums.dart';
import '../time/calendar.dart';
import 'balances.dart';
import 'ledger_entry.dart';
import 'ledger_role.dart';

/// Which money accounts a figure reads (doc 20 §7.1). Picking accounts
/// picks the postings that are summed, never other rules: the journal
/// stays, with daily Fuliza charges on the accounts picked; a move to or
/// from an account not picked counts as money out or in; entries on no
/// account (interest added to a loan, a bill paid from outside the app)
/// count only for the whole space ([AccountScope.all]).
sealed class AccountScope {
  const AccountScope();

  /// The accounts [ids].
  const factory AccountScope.ids(Set<int> ids) = _Ids;

  /// The whole space: every account, and what is on none.
  static const all = _All();

  /// Every money account of the space, and nothing on no account: what
  /// the lines of a list add up to.
  static const everyAccount = _EveryAccount();

  /// Every account still tracked (not set aside as untracked).
  static const tracked = _Kind(_KindOf.tracked);

  /// Accounts whose money counts in On hand (not savings).
  static const dayToDay = _Kind(_KindOf.dayToDay);

  /// Savings accounts.
  static const savings = _Kind(_KindOf.savings);

  /// Every account but those that hold money for, or of, another space.
  static const excludeBetweenSpaces = _Kind(_KindOf.excludeBetweenSpaces);

  /// The ids of the accounts this scope picks of [accounts], or null for
  /// the whole space. [untracked] are the accounts no longer tracked.
  Set<int>? pick(
    Iterable<AccountOpening> accounts, {
    Set<int> untracked = const {},
  });
}

final class _All extends AccountScope {
  const _All();

  @override
  Set<int>? pick(
    Iterable<AccountOpening> accounts, {
    Set<int> untracked = const {},
  }) => null;

  @override
  String toString() => 'AccountScope.all';
}

final class _EveryAccount extends AccountScope {
  const _EveryAccount();

  @override
  Set<int>? pick(
    Iterable<AccountOpening> accounts, {
    Set<int> untracked = const {},
  }) => null;

  @override
  String toString() => 'AccountScope.everyAccount';
}

enum _KindOf { tracked, dayToDay, savings, excludeBetweenSpaces }

final class _Kind extends AccountScope {
  const _Kind(this.kind);

  final _KindOf kind;

  @override
  Set<int> pick(
    Iterable<AccountOpening> accounts, {
    Set<int> untracked = const {},
  }) => {
    for (final a in accounts)
      if (switch (kind) {
        _KindOf.tracked => !untracked.contains(a.id),
        _KindOf.dayToDay => !untracked.contains(a.id) && !a.isSavings,
        _KindOf.savings => a.isSavings,
        _KindOf.excludeBetweenSpaces =>
          a.type != AccountType.heldForSpace &&
              a.type != AccountType.ownersAccount,
      })
        a.id,
  };

  @override
  String toString() => 'AccountScope.${kind.name}';
}

final class _Ids extends AccountScope {
  const _Ids(this.ids);

  final Set<int> ids;

  @override
  Set<int> pick(
    Iterable<AccountOpening> accounts, {
    Set<int> untracked = const {},
  }) => {...ids};

  @override
  bool operator ==(Object other) =>
      other is _Ids &&
      other.ids.length == ids.length &&
      other.ids.containsAll(ids);

  @override
  int get hashCode => Object.hashAllUnordered(ids);

  @override
  String toString() => 'AccountScope.ids($ids)';
}

/// [entries] as the accounts [picked] see them (all of them when null):
/// entries on other accounts, and those on no account, are left out; a
/// move between two picked accounts stays a move; a move to or from an
/// account not picked counts as money out or in
/// ([LedgerEntry.asMoneyOutOrIn]).
List<LedgerEntry> entriesOnAccounts(
  List<LedgerEntry> entries,
  Set<int>? picked,
) {
  if (picked == null) return entries;
  final accountOf = {for (final e in entries) e.id: e.accountId};
  int? otherAccount(LedgerEntry e) {
    if (roleOf(e) != LedgerRole.ownTransfer) return null;
    return e.transferAccountId ?? accountOf[e.transferPairId];
  }

  return [
    for (final e in entries)
      if (picked.contains(e.accountId))
        if (otherAccount(e) case final other? when !picked.contains(other))
          e.asMoneyOutOrIn()
        else
          e,
  ];
}

/// Accrual (the default) or cash. A cash figure is named so on its page.
enum Basis { accrual, cash }

/// Which records count by how they are known (doc 20 §7.1). Open items in
/// scope are always reported beside the figure ([LedgerFigure.incomplete]).
enum ReconFilter {
  /// Every record.
  all,

  /// Leaves out what the app inferred and nobody confirmed: a move paired
  /// with another by a guess.
  excludeInferred,

  /// Only records a message or a statement shows.
  verifiedOnly;

  /// Whether [e] counts under this filter.
  bool admits(LedgerEntry e) => switch (this) {
    all => true,
    excludeInferred => e.guessedPairId == null,
    verifiedOnly =>
      !e.isOffAccount &&
          !e.isOutsidePayment &&
          (e.source == TransactionSource.sms ||
              e.source == TransactionSource.statement),
  };
}

/// What one figure covers (doc 20 §7.1): one space, a period of Nairobi
/// days `[from, to)`, one reporting currency, some accounts, a basis, a
/// reconciliation filter and the instant balances are read at.
///
/// A filter changes which postings are summed, never the accounting rules:
/// [accounts], [period] and [recon] narrow what is summed; none of them
/// switches [basis], drops a journal source or falls back to reading
/// records alone. Track Fuliza is not part of a scope: it is a flag of the
/// widgets that show Fuliza (D12).
class FinancialScope {
  FinancialScope({
    required this.spaceId,
    required this.from,
    required this.to,
    required this.asOf,
    String? currency,
    this.accounts = AccountScope.all,
    this.basis = Basis.accrual,
    this.recon = ReconFilter.all,
  }) : currency = currency ?? BaseCurrency.code;

  /// The Nairobi days [first] to [last], both included; balances read at
  /// the end of [last] unless [asOf] says otherwise.
  factory FinancialScope.days(
    String spaceId,
    CalendarDate first,
    CalendarDate last, {
    DateTime? asOf,
    String? currency,
    AccountScope accounts = AccountScope.all,
    Basis basis = Basis.accrual,
    ReconFilter recon = ReconFilter.all,
  }) {
    final to = last.addDays(1).startInstant;
    return FinancialScope(
      spaceId: spaceId,
      from: first.startInstant,
      to: to,
      asOf: asOf ?? to,
      currency: currency,
      accounts: accounts,
      basis: basis,
      recon: recon,
    );
  }

  /// The Nairobi month [month].
  factory FinancialScope.month(
    String spaceId,
    YearMonth month, {
    DateTime? asOf,
    String? currency,
    AccountScope accounts = AccountScope.all,
    Basis basis = Basis.accrual,
    ReconFilter recon = ReconFilter.all,
  }) => FinancialScope.days(
    spaceId,
    month.firstDay,
    month.lastDay,
    asOf: asOf,
    currency: currency,
    accounts: accounts,
    basis: basis,
    recon: recon,
  );

  /// The open space; figures never mix spaces.
  final String spaceId;

  /// The period's first instant, included.
  final DateTime from;

  /// The instant after the period, excluded.
  final DateTime to;

  /// The reporting currency. Records in others are not summed: they are
  /// listed as unconverted ([Incomplete.unconvertedCurrency]).
  final String currency;
  final AccountScope accounts;
  final Basis basis;
  final ReconFilter recon;

  /// The instant balances are read at (just before it).
  final DateTime asOf;

  /// This scope over [accounts] instead.
  FinancialScope withAccounts(AccountScope accounts) => FinancialScope(
    spaceId: spaceId,
    from: from,
    to: to,
    asOf: asOf,
    currency: currency,
    accounts: accounts,
    basis: basis,
    recon: recon,
  );

  /// This scope over `[from, to)` instead, balances read at [to].
  FinancialScope withPeriod(DateTime from, DateTime to) => FinancialScope(
    spaceId: spaceId,
    from: from,
    to: to,
    asOf: to,
    currency: currency,
    accounts: accounts,
    basis: basis,
    recon: recon,
  );

  @override
  bool operator ==(Object other) =>
      other is FinancialScope &&
      other.spaceId == spaceId &&
      other.from == from &&
      other.to == to &&
      other.asOf == asOf &&
      other.currency == currency &&
      other.accounts == accounts &&
      other.basis == basis &&
      other.recon == recon;

  @override
  int get hashCode =>
      Object.hash(spaceId, from, to, asOf, currency, accounts, basis, recon);
}

/// Why a figure may not be the whole story (doc 20 §7.1).
enum Incomplete {
  /// An account in scope has no known opening, so its balance is a sum
  /// from zero.
  unknownOpening,

  /// Records in scope are in another currency than the figure's and are
  /// not in it.
  unconvertedCurrency,

  /// A reported balance left a gap in scope that nobody has sorted.
  openReconItems,

  /// Records the app inferred, not confirmed, are counted.
  inferredCounted,
}
