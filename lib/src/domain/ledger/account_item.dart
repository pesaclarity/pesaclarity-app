/// An account's open reconciliation item (audit SS-1): a stretch whose
/// balance the records do not explain, such as an opening the person typed
/// that a later statement disagrees with. It never changes a balance: the
/// books follow the evidence, and this keeps the difference in sight until
/// the person explains it.
class AccountItem {
  const AccountItem({
    required this.id,
    required this.accountId,
    required this.accountName,
    required this.at,
    required this.amountMinor,
    required this.currency,
    this.typedMinor,
    this.fuliza = false,
  });

  final int id;
  final int accountId;
  final String accountName;

  /// When the balances disagree.
  final DateTime at;

  /// Signed: what the person said less what the evidence says.
  final int amountMinor;
  final String currency;

  /// What the person typed then, when kept: for [fuliza], what they said
  /// is owed.
  final int? typedMinor;

  /// Of the Fuliza owed on the account (FZ-1), not its balance.
  final bool fuliza;

  /// What the evidence said then: the typed figure less the difference.
  /// For [fuliza], what the records counted as owed.
  int? get statedMinor => typedMinor == null ? null : typedMinor! - amountMinor;
}
