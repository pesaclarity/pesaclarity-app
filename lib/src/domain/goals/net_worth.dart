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
    this.outsideDebtsMinor = 0,
    this.fulizaInDebtsCountedMinor = 0,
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
  /// Borrowed money no debt holds counts beside the debts, never instead
  /// of them ([borrowingOutsideDebts]), less what the person said was not
  /// borrowed ([notBorrowed], transaction ids).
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
    Set<int> notBorrowed = const {},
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
    // Debts by currency, in [base] at [at].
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

    // Borrowed money no debt in Debts holds, by currency ([borrowedOutside
    // Debts]); none without [entries].
    Map<String, int> outsideAt(DateTime at) => {
      if (list != null)
        for (final c in {for (final a in accounts) a.currency})
          c: borrowedOutsideDebts(
            accounts,
            list,
            currency: c,
            at: at,
            notBorrowed: notBorrowed,
          ),
    };
    // What is owed in each currency: the debts in Debts plus the borrowed
    // money no debt holds, never the larger of the two (Phase 1, NW-1). A
    // loan entered in Debts by hand for money that came in unlinked counts
    // in both until the person says it is that debt ("Is this one of your
    // debts?"); nothing is matched by amount.
    Map<String, int> owedBy(Map<String, int> debts, DateTime at) {
      final outside = outsideAt(at);
      return {
        for (final c in {...debts.keys, ...outside.keys})
          if ((debts[c] ?? 0) + (outside[c] ?? 0) case final owed
              when owed != 0 || debts.containsKey(c))
            c: owed,
      };
    }

    final owedThen = {...debtsOwedElsewhere};
    for (final MapEntry(key: c, value: minor)
        in debtsRepaidThisMonthElsewhere.entries) {
      owedThen[c] = (owedThen[c] ?? 0) + minor;
    }
    final registeredNow = {
      ...debtsOwedElsewhere,
      base: debtsOwedMinor - countedTwice(now),
    };
    // Of the borrowed money that came in this month, what no debt holds:
    // the start of the month counts it as borrowed outside Debts (none
    // then), so only the rest made a debt new since.
    final takenOutside = list == null
        ? 0
        : borrowedInto(accounts, [
            for (final e in list)
              if (!e.occurredAt.isBefore(monthStart) &&
                  !e.occurredAt.isAfter(now) &&
                  !e.borrowedForDebt &&
                  !notBorrowed.contains(e.id))
                e,
          ], currency: base);
    final registeredThen = {
      ...owedThen,
      base:
          debtsOwedMinor -
          countedTwice(monthStart) +
          debtsRepaidThisMonthMinor -
          (debtsTakenThisMonthMinor - takenOutside),
    };
    final debtsNow = elsewhereAt(owedBy(registeredNow, now), now);
    return NetWorth(
      assetsMinor: worthAt(now, monthStart: false) + lentOutstandingMinor,
      debtsMinor: debtsNow,
      startOfMonthMinor:
          worthAt(monthStart, monthStart: true) +
          lentOutstandingAtMonthStartMinor -
          elsewhereAt(owedBy(registeredThen, monthStart), monthStart),
      outsideDebtsMinor: debtsNow - elsewhereAt(registeredNow, now),
      fulizaInDebtsCountedMinor: countedTwice(now),
      leftOutAccountIds: leftOut,
      leftOutDebtCurrencies: missingDebts,
    );
  }

  final int assetsMinor;
  final int debtsMinor;
  final int startOfMonthMinor;

  /// What [debtsMinor] holds beyond the debts in Debts: borrowed money no
  /// debt holds ([borrowedOutsideDebts]), in base units.
  final int outsideDebtsMinor;

  /// Of the debts registered as Fuliza, what M-Pesa's Fuliza owed already
  /// counts, so [debtsMinor] leaves it out.
  final int fulizaInDebtsCountedMinor;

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

/// Borrowed money in [currency] still owed at [at] (every entry when null)
/// that no debt in Debts holds ([borrowingOutsideDebts]), added up.
int borrowedOutsideDebts(
  Iterable<AccountOpening> accounts,
  Iterable<LedgerEntry> entries, {
  String? currency,
  DateTime? at,
  Set<int> notBorrowed = const {},
}) => borrowingOutsideDebts(
  accounts,
  entries,
  currency: currency,
  at: at,
  notBorrowed: notBorrowed,
).fold(0, (sum, b) => sum + b.leftMinor);

/// Borrowed money in [currency] still owed at [at] (every entry when null)
/// that no debt in Debts holds, oldest first, each with what of it is
/// still owed: loans that came into [accounts], read as [borrowedInto]
/// reads them, not filed as borrowed for a debt
/// ([LedgerEntry.borrowedForDebt]) and not answered "Not borrowed"
/// ([notBorrowed], transaction ids). Loan repayments linked to no debt
/// come off the oldest first, principal only, never below zero; one for a
/// loan from before the records can then never make money owed to the
/// person. A repayment linked to a debt repays that debt, so it comes off
/// Debts, not this (Phase 1, NW-1). Fuliza is left out: its owed comes off
/// the M-Pesa balance.
///
/// Each one left is asked about ("Is this one of your debts?"): a debt
/// entered by hand for the same money counts beside it until the person
/// links the two, never matched by amount.
List<({LedgerEntry entry, int leftMinor})> borrowingOutsideDebts(
  Iterable<AccountOpening> accounts,
  Iterable<LedgerEntry> entries, {
  String? currency,
  DateTime? at,
  Set<int> notBorrowed = const {},
}) {
  currency ??= BaseCurrency.code;
  final opened = {
    for (final a in accounts)
      if (a.currency == currency) a.id: a.openingDate,
  };
  final counted = [
    for (final e in entries)
      if (opened[e.accountId] case final from?
          when !e.occurredAt.isBefore(from) &&
              (at == null || !e.occurredAt.isAfter(at)))
        e,
  ]..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
  final held = <({LedgerEntry entry, int leftMinor})>[];
  for (final e in counted) {
    if (e.kind == TransactionKind.fulizaDraw ||
        e.kind == TransactionKind.fulizaRepayment) {
      continue;
    }
    final role = roleOf(e);
    if (e.isInflow &&
        role == LedgerRole.borrowing &&
        !e.borrowedForDebt &&
        !notBorrowed.contains(e.id)) {
      held.add((entry: e, leftMinor: e.amountMinor));
    } else if (e.isOutflow &&
        role == LedgerRole.debtRepayment &&
        !e.repaysDebt) {
      var principal = e.amountMinor - interestOf(e);
      for (var i = 0; i < held.length && principal > 0; i++) {
        final take = min(principal, held[i].leftMinor);
        if (take == 0) continue;
        held[i] = (entry: held[i].entry, leftMinor: held[i].leftMinor - take);
        principal -= take;
      }
    }
  }
  return [
    for (final b in held)
      if (b.leftMinor > 0) b,
  ];
}
