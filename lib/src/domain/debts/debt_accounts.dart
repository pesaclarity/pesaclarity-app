import '../enums.dart';
import '../ledger/balances.dart';

/// Whether a debt of [type] is owed on one of the person's own accounts:
/// Fuliza on an M-Pesa line, an overdraft on a bank account. Such a debt
/// counts once, through the account, when it is linked to it (Phase 1,
/// NW-2, NW-3).
bool isOwedOnAnAccount(DebtType type) =>
    type == DebtType.fuliza || type == DebtType.overdraft;

/// The accounts a debt of [type] in [currency] could be owed on, by id:
/// M-Pesa lines that owe Fuliza ([fulizaOwed] above zero) for Fuliza, bank
/// accounts overdrawn ([worth] below zero) for an overdraft. Never chosen
/// by amount. With exactly one, the debt is linked to it; with several,
/// the person is asked which.
List<int> debtAccountCandidates({
  required DebtType type,
  required String currency,
  required Iterable<AccountOpening> accounts,
  required int Function(AccountOpening account) fulizaOwed,
  required int Function(AccountOpening account) worth,
}) => [
  for (final a in accounts)
    if (a.currency == currency &&
        switch (type) {
          DebtType.fuliza => a.canOweFuliza && fulizaOwed(a) > 0,
          DebtType.overdraft => a.type == AccountType.bank && worth(a) < 0,
          _ => false,
        })
      a.id,
];
