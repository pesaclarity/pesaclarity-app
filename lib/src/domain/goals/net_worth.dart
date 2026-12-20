import 'dart:math';

import '../../core/money/money.dart';
import '../books/book_account.dart';
import '../books/journal_balances.dart';
import '../enums.dart';
import '../ledger/balances.dart';
import '../ledger/ledger_entry.dart';
import '../ledger/ledger_role.dart';
import '../time/calendar.dart';

/// What the user owns less what they owe, now and at the start of the month.
class NetWorth {
  const NetWorth({
    required this.assetsMinor,
    required this.debtsMinor,
    required this.startOfMonthMinor,
  });

  /// Net worth at [now] in [currency]: every account balance (Fuliza owed
  /// taken off whether or not Fuliza is shown, D12), money on its way between the person's accounts (Money in
  /// transit: still theirs, C4), plus money lent
  /// and still owed back, less every debt.
  ///
  /// [fulizaInDebtsMinor] is what debts registered as Fuliza make of
  /// [debtsOwedMinor]. Up to what M-Pesa's own Fuliza owed already takes
  /// off its balance, it is the same debt, counted once (D11); beyond
  /// that, as when no M-Pesa messages are read, it counts as a debt.
  ///
  /// The start of the month uses balances just before the month began (an
  /// account opened since counts its opening balance, which it held
  /// already), the
  /// lent money then outstanding, and today's debts plus what was repaid on
  /// them since, less [debtsTakenThisMonthMinor], the borrowed money that
  /// came in since (see [borrowedInto]): a loan taken this month was not
  /// owed when the month began, so the money it brought is not a gain.
  factory NetWorth.at({
    required DateTime now,
    required Iterable<AccountOpening> accounts,
    required JournalBalances balances,
    required int debtsOwedMinor,
    required int debtsRepaidThisMonthMinor,
    required int debtsTakenThisMonthMinor,
    required int lentOutstandingMinor,
    required int lentOutstandingAtMonthStartMinor,
    int fulizaInDebtsMinor = 0,
    String? currency,
  }) {
    currency ??= BaseCurrency.code;
    final monthStart = YearMonth.local(now).startInstant;
    bool inCurrency(AccountOpening a) => a.currency == currency;
    // Fuliza owed on M-Pesa that a debt registered as Fuliza also counts.
    int countedTwice(DateTime at) {
      final owed = accounts
          .where(inCurrency)
          .fold<int>(
            0,
            (sum, a) => sum + balances.fulizaOwedCountedAt(a, at: at),
          );
      return min(max(fulizaInDebtsMinor, 0), owed);
    }

    int transitAt(DateTime at) => balances.balanceOf(
      BookAccount.moneyInTransit,
      currency: currency!,
      at: at,
    );
    final balancesNow =
        balances.totalWorthAt(accounts, at: now, where: inCurrency) +
        transitAt(now);
    // An account opened this month brought its opening balance with it:
    // money the person already had, found, not gained (audit PF-14).
    final balancesThen =
        balances.totalWorthAt(
          accounts,
          at: monthStart,
          where: (a) => inCurrency(a) && a.openingDate.isBefore(monthStart),
        ) +
        accounts
            .where((a) => inCurrency(a) && !a.openingDate.isBefore(monthStart))
            .fold<int>(0, (sum, a) => sum + a.openingBalanceMinor) +
        transitAt(monthStart);
    return NetWorth(
      assetsMinor: balancesNow + lentOutstandingMinor,
      debtsMinor: debtsOwedMinor - countedTwice(now),
      startOfMonthMinor:
          balancesThen +
          lentOutstandingAtMonthStartMinor -
          (debtsOwedMinor -
              countedTwice(monthStart) +
              debtsRepaidThisMonthMinor -
              debtsTakenThisMonthMinor),
    );
  }

  final int assetsMinor;
  final int debtsMinor;
  final int startOfMonthMinor;

  int get valueMinor => assetsMinor - debtsMinor;

  /// Change since the month began; positive is better.
  int get changeThisMonthMinor => valueMinor - startOfMonthMinor;
}

/// Borrowed money that came into [accounts] in [entries], in [currency]: a
/// loan landing in an account, which is owed back and not earned. Fuliza
/// draws are left out, since Fuliza owed is taken off the M-Pesa balance
/// rather than counted with the debts. So is money from before an account's
/// opening balance, which holds it already.
int borrowedInto(
  Iterable<AccountOpening> accounts,
  Iterable<LedgerEntry> entries, {
  String? currency,
}) {
  currency ??= BaseCurrency.code;
  final opened = {
    for (final a in accounts)
      if (a.currency == currency) a.id: a.openingDate,
  };
  var total = 0;
  for (final e in entries) {
    final from = opened[e.accountId];
    if (from == null || e.occurredAt.isBefore(from) || !e.isInflow) continue;
    if (e.kind == TransactionKind.fulizaDraw) continue;
    if (roleOf(e) == LedgerRole.borrowing) total += e.amountMinor;
  }
  return total;
}
