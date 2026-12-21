import 'dart:math';

import '../../core/money/exchange_rates.dart';
import '../../core/money/money.dart';
import '../books/book_account.dart';
import '../books/journal_balances.dart';
import '../enums.dart';
import '../ledger/balances.dart';
import '../ledger/bank_balances.dart';
import '../ledger/ledger_entry.dart';
import '../ledger/ledger_role.dart';
import '../time/calendar.dart';

/// What the user owns less what they owe, now and at the start of the month.
class NetWorth {
  const NetWorth({
    required this.assetsMinor,
    required this.debtsMinor,
    required this.startOfMonthMinor,
    this.leftOutAccountIds = const {},
    this.leftOutDebtCurrencies = const {},
  });

  /// Net worth at [now] in [currency]: every account balance (Fuliza owed
  /// taken off whether or not Fuliza is shown, D12), money on its way
  /// between the person's accounts (Money in transit: still theirs, C4),
  /// money paid into savings held outside the tracked accounts (Savings in
  /// the journal, an asset: E8), plus money lent and still owed back, less
  /// every debt.
  ///
  /// An account in another currency counts at the [converter]'s rate for
  /// the day; with no rate it is left out ([leftOutAccountIds]), never
  /// added as base units (E4). So is an account whose balance nothing
  /// anchors in [entries] ([isUnanchored]): what its entries add up to from
  /// zero is no balance. Without [entries] every account counts.
  ///
  /// [debtsOwedMinor] and [debtsRepaidThisMonthMinor] are the debts in
  /// [currency]; [debtsOwedElsewhere] and [debtsRepaidThisMonthElsewhere]
  /// those in other currencies, by currency, converted the same way or
  /// left out ([leftOutDebtCurrencies], E12).
  ///
  /// [fulizaInDebtsMinor] is what debts registered as Fuliza make of
  /// [debtsOwedMinor]. Up to what M-Pesa's own Fuliza owed already takes
  /// off its balance, it is the same debt, counted once (D11); beyond
  /// that, as when no M-Pesa messages are read, it counts as a debt.
  ///
  /// The start of the month uses balances just before the month began (an
  /// account opened since counts its opening balance, which it held
  /// already), the lent money then outstanding, and today's debts plus what
  /// was repaid on them since, less [debtsTakenThisMonthMinor], the
  /// borrowed money that came in since (see [borrowedInto]): a loan taken
  /// this month was not owed when the month began, so the money it brought
  /// is not a gain.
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
    CurrencyConverter? converter,
    Iterable<LedgerEntry>? entries,
    Map<String, int> debtsOwedElsewhere = const {},
    Map<String, int> debtsRepaidThisMonthElsewhere = const {},
  }) {
    final base = currency ?? BaseCurrency.code;
    final monthStart = YearMonth.local(now).startInstant;

    // [minor] of [from] in [base] at [at]; null with no rate.
    int? inBase(int minor, String from, DateTime at) => from == base
        ? minor
        : converter?.convertTo(minor, from, base, at)?.minor;
    bool converts(String from) => inBase(0, from, now) != null;

    final list = entries?.toList();
    final leftOut = <int>{
      for (final a in accounts)
        if (!converts(a.currency) || (list != null && isUnanchored(a, list)))
          a.id,
    };
    final counted = [
      for (final a in accounts)
        if (!leftOut.contains(a.id)) a,
    ];
    final currencies = {base, for (final a in counted) a.currency};

    // Fuliza owed on M-Pesa that a debt registered as Fuliza also counts.
    int countedTwice(DateTime at) {
      final owed = counted
          .where((a) => a.currency == base)
          .fold<int>(
            0,
            (sum, a) => sum + balances.fulizaOwedCountedAt(a, at: at),
          );
      return min(max(fulizaInDebtsMinor, 0), owed);
    }

    // What the counted accounts in each currency, with money in transit
    // and outside savings in it, are worth at [at], in [base]. At the
    // month's start an account opened since counts its opening balance.
    int worthAt(DateTime at, {required bool monthStart}) {
      var total = 0;
      for (final c in currencies) {
        bool opened(AccountOpening a) =>
            monthStart && !a.openingDate.isBefore(at);
        final own = counted.where((a) => a.currency == c);
        final minor =
            balances.totalWorthAt(own, at: at, where: (a) => !opened(a)) +
            own
                .where(opened)
                .fold<int>(0, (sum, a) => sum + a.openingBalanceMinor) +
            balances.balanceOf(
              BookAccount.moneyInTransit,
              currency: c,
              at: at,
            ) +
            balances.balanceOf(BookAccount.savings, currency: c, at: at);
        total += inBase(minor, c, at) ?? inBase(minor, c, now)!;
      }
      return total;
    }

    final missingDebts = <String>{};
    // Debts in other currencies than [base], in [base] at [at].
    int elsewhereAt(Map<String, int> byCurrency, DateTime at) {
      var total = 0;
      for (final MapEntry(key: c, value: minor) in byCurrency.entries) {
        if (c == base) {
          total += minor;
          continue;
        }
        final converted = inBase(minor, c, at) ?? inBase(minor, c, now);
        if (converted == null) {
          missingDebts.add(c);
        } else {
          total += converted;
        }
      }
      return total;
    }

    final owedThen = {...debtsOwedElsewhere};
    for (final MapEntry(key: c, value: minor)
        in debtsRepaidThisMonthElsewhere.entries) {
      owedThen[c] = (owedThen[c] ?? 0) + minor;
    }
    return NetWorth(
      assetsMinor: worthAt(now, monthStart: false) + lentOutstandingMinor,
      debtsMinor:
          debtsOwedMinor -
          countedTwice(now) +
          elsewhereAt(debtsOwedElsewhere, now),
      startOfMonthMinor:
          worthAt(monthStart, monthStart: true) +
          lentOutstandingAtMonthStartMinor -
          (debtsOwedMinor -
              countedTwice(monthStart) +
              debtsRepaidThisMonthMinor -
              debtsTakenThisMonthMinor +
              elsewhereAt(owedThen, monthStart)),
      leftOutAccountIds: leftOut,
      leftOutDebtCurrencies: missingDebts,
    );
  }

  final int assetsMinor;
  final int debtsMinor;
  final int startOfMonthMinor;

  /// Accounts not counted: in a currency with no rate, or with a balance
  /// nothing anchors.
  final Set<int> leftOutAccountIds;

  /// Currencies of debts not counted, for want of a rate.
  final Set<String> leftOutDebtCurrencies;

  /// Whether every account and debt is counted.
  bool get isComplete =>
      leftOutAccountIds.isEmpty && leftOutDebtCurrencies.isEmpty;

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
