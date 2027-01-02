import '../enums.dart';
import 'ledger_entry.dart';

/// What an entry means for the user's money, after the honesty rules.
enum LedgerRole {
  /// Counts as spending.
  spending,

  /// Counts as income.
  income,

  /// A bank or wallet charge, counted as a fee.
  fee,

  /// Tax paid.
  tax,

  /// Money moved between the user's own accounts. Never spending or income.
  ownTransfer,

  /// Borrowed money arriving, such as a Fuliza draw or a family loan.
  borrowing,

  /// Paying back a debt. The Fuliza fee share is split out by
  /// [FulizaLedger].
  debtRepayment,

  /// Interest on a loan, filed under Loan interest: a financial cost
  /// beside fees, never ordinary spending, and never off what is owed
  /// (HX-35). Interest given back (money in under it) takes off. The
  /// interest part of a loan repayment counts the same way through
  /// [loanInterestOf], so interest counts once however it was recorded.
  loanInterest,

  /// Money put into savings.
  saving,

  /// Money received from someone the user has not named yet. Neutral until
  /// they say whether it was a gift, a loan or a repayment.
  awaitingPayee,

  /// A reversal or refund. Inflows reduce spending; outflows reduce income.
  reversal,

  /// A bank or wallet charge given back (a charge coming in): it reduces
  /// fees, as the charge it returns added to them, never spending (HX-36).
  feeRefund,

  /// A balance correction the person recorded: it sets an account's balance
  /// right and is never income, spending or tax. A payment and the reversal
  /// that took it back count as this too: together they changed nothing.
  correction,

  /// Money between two spaces that is neither side's income or spending
  /// (decision 0027): what a payment switched to another space leaves where
  /// its account lives, or a correction of another space's part ("Set the
  /// stall's part"). Counts in neither money in nor money out.
  betweenSpaces,

  /// Money lent to a friend or relative, or their paying it back, linked to
  /// the loan in Lent and borrowed ("I lent this", "Paying me back"). It
  /// moves what they owe the person (Owed to you in the journal), so it is
  /// never spending or income, money in or money out.
  lending,

  /// Money the person hid from totals (decision 0036), such as a dinner
  /// the office paid back: it still moves its account, as its message says,
  /// and counts in no total, its fee neither. The journal posts its other
  /// side to Left out of totals.
  leftOut,
}

/// Roles that never count as spending or income.
const neutralRoles = {
  LedgerRole.ownTransfer,
  LedgerRole.borrowing,
  LedgerRole.awaitingPayee,
  LedgerRole.correction,
  LedgerRole.betweenSpaces,
  LedgerRole.lending,
  LedgerRole.leftOut,
};

/// Whether [entry] is money that arrived: income, or money from someone the
/// person has not named yet (it arrived, though it is not yet income, a
/// gift or a loan). Never own transfers (money moved between the person's
/// own accounts, savings included), borrowing (a Fuliza draw or a loan:
/// owed back, not earned), reversals and refunds (the person's own money
/// coming back, which lowers spending) or balance corrections. Money in as
/// Ask, Home's week by week and the income pattern count it; Activity's
/// Money in also lists borrowing and refunds.
bool isMoneyArrived(LedgerEntry entry) {
  if (!entry.isInflow) return false;
  final role = roleOf(entry);
  return role == LedgerRole.income || role == LedgerRole.awaitingPayee;
}

/// What [entry] adds to money in: its amount when it arrived
/// ([isMoneyArrived]), otherwise zero. The year's "brought in" and every
/// money in total read it.
int moneyInOf(LedgerEntry entry) =>
    isMoneyArrived(entry) ? entry.amountMinor : 0;

/// Whether [entry] leaves the ledger-level totals: a move between the
/// person's own accounts (both sides are theirs, so it cancels out), a
/// balance record or correction, a payment and the reversal that took it
/// back, or a row the person hid from totals. Reads only how the entry was
/// matched or hidden, never a label.
bool cancelsOut(LedgerEntry entry) =>
    entry.isBalanceRecord ||
    entry.transferPairId != null ||
    entry.transferAccountId != null ||
    entry.kind == TransactionKind.roundUp ||
    entry.kind == TransactionKind.correction ||
    entry.reversedPair ||
    // Hidden from totals by the person, unless it is matched as a move or
    // a loan, which win (E10).
    roleOf(entry) == LedgerRole.leftOut;

/// What [entry] adds to money in at the ledger level: every inflow, with
/// any category or none, less money given back by a reversal going out.
/// Only [cancelsOut] entries stay out. Nothing depends on tagging income.
int ledgerInOf(LedgerEntry entry) {
  if (cancelsOut(entry)) return 0;
  if (entry.kind == TransactionKind.reversal) {
    return entry.isOutflow ? -entry.amountMinor : 0;
  }
  return entry.isInflow ? entry.amountMinor : 0;
}

/// What [entry] adds to money out at the ledger level: every outflow and
/// its charge, less a reversal coming back. Only [cancelsOut] entries stay
/// out, except the charge on a move between own accounts or on a payment
/// that was reversed: that money left and did not come back (A9, A11).
int ledgerOutOf(LedgerEntry entry) {
  if (cancelsOut(entry)) {
    final moved =
        entry.transferPairId != null ||
        entry.transferAccountId != null ||
        entry.reversedPair;
    return moved && entry.isOutflow && !entry.isBalanceRecord
        ? entry.feeMinor
        : 0;
  }
  if (entry.kind == TransactionKind.reversal) {
    return entry.isInflow ? -entry.amountMinor : 0;
  }
  return (entry.isOutflow ? entry.amountMinor : 0) + entry.feeMinor;
}

/// Applies the spec's "rules that keep the numbers honest" to one entry.
///
/// Own transfers win over everything else. Inflows with a named payee are
/// classified by the payee's category type; a payee with no category counts
/// as income, shown as Uncategorised.
LedgerRole roleOf(LedgerEntry entry) {
  if (entry.isBalanceRecord) return LedgerRole.betweenSpaces;
  // A split payment's part that counts in another space.
  if (entry.awayHeldForAccountId != null) return LedgerRole.betweenSpaces;
  if (entry.linkedSpaceId != null && entry.isCorrection) {
    return LedgerRole.betweenSpaces;
  }
  if (entry.kind == TransactionKind.correction) return LedgerRole.correction;
  // Money taken back by a reversal, such as money received by mistake.
  if (entry.reversedPair) return LedgerRole.correction;
  if (entry.lentLoanId != null) return LedgerRole.lending;
  if (entry.transferPairId != null ||
      entry.transferAccountId != null ||
      entry.categoryType == CategoryType.transfer) {
    return LedgerRole.ownTransfer;
  }
  // Linked to a debt in Debts: the register takes it off what is owed, so
  // it is repaying, never spending too.
  if (entry.repaysDebt && entry.isOutflow) return LedgerRole.debtRepayment;
  // Hidden from totals, unless it has since been matched as an own
  // transfer or linked to a loan, which win as they always do.
  if (entry.hiddenFromTotals) return LedgerRole.leftOut;

  switch (entry.kind) {
    case TransactionKind.roundUp:
      return LedgerRole.ownTransfer;
    case TransactionKind.fulizaDraw:
      return LedgerRole.borrowing;
    case TransactionKind.fulizaRepayment || TransactionKind.loanRepayment:
      return LedgerRole.debtRepayment;
    case TransactionKind.charge:
      return entry.isInflow ? LedgerRole.feeRefund : LedgerRole.fee;
    case TransactionKind.reversal when entry.unpairedReversal:
      return entry.isInflow ? LedgerRole.awaitingPayee : LedgerRole.reversal;
    case TransactionKind.reversal:
      return LedgerRole.reversal;
    case TransactionKind.correction:
      return LedgerRole.correction;
    // Cash taken out at an agent or put in: the person's own money moving
    // between the wallet and their hand, never spending or income, unless
    // they filed it under a category of their own.
    case TransactionKind.withdrawal when entry.categoryType == null:
      return LedgerRole.ownTransfer;
    case TransactionKind.deposit when entry.categoryType == null:
      return LedgerRole.ownTransfer;
    case TransactionKind.sent ||
        TransactionKind.received ||
        TransactionKind.paybill ||
        TransactionKind.till ||
        TransactionKind.withdrawal ||
        TransactionKind.deposit ||
        TransactionKind.airtime ||
        TransactionKind.bank:
      break;
  }

  // Loan interest is a financial cost however it was recorded (HX-35).
  if (entry.isLoanInterest && entry.categoryType == CategoryType.expense) {
    return LedgerRole.loanInterest;
  }

  if (entry.isInflow) {
    // Money in nobody filed waits to be reviewed rather than counting as
    // income, in every space (audit PF-01, PF-09, LG-11; owner's decision of
    // 26 December 2026 for business spaces, D15): a loan a bank paid in
    // reads just like pay or a sale. Filed salary and filed sales count.
    if (entry.categoryType == null) return LedgerRole.awaitingPayee;
    return switch (entry.categoryType) {
      CategoryType.debt => LedgerRole.borrowing,
      // Money back from savings comes out of them (E6), and a refund filed
      // under Tax takes off tax paid (E7): neither is income.
      CategoryType.savings => LedgerRole.saving,
      CategoryType.tax => LedgerRole.tax,
      CategoryType.expense => LedgerRole.reversal,
      CategoryType.income || CategoryType.transfer || null => LedgerRole.income,
    };
  }

  return switch (entry.categoryType) {
    CategoryType.debt => LedgerRole.debtRepayment,
    CategoryType.savings => LedgerRole.saving,
    CategoryType.tax => LedgerRole.tax,
    // Money out filed under an income category gives income back, as a
    // reversal going out does: it reduces income, never counts as
    // spending (HX-37).
    CategoryType.income => LedgerRole.reversal,
    CategoryType.expense ||
    CategoryType.transfer ||
    null => LedgerRole.spending,
  };
}

/// What [entry]'s own transaction cost adds to fees: none for one hidden
/// from totals. Every sum of fees that reads entries rather than the
/// journal takes them from here.
int feeOf(LedgerEntry entry) =>
    roleOf(entry) == LedgerRole.leftOut ? 0 : entry.feeMinor;

/// Whether [entry] counts in totals at all: not hidden from them.
bool countsInTotals(LedgerEntry entry) => roleOf(entry) != LedgerRole.leftOut;

/// What [entry] adds to spending as it reads alone: its amount when it is
/// spending, less a refund's (a reversal coming in), otherwise zero. The
/// one rule every spending figure (totals, categories, budgets, charts,
/// tags, summaries) follows, so they all add up to the same number.
int spendingOf(LedgerEntry entry) => switch (roleOf(entry)) {
  LedgerRole.spending => entry.amountMinor,
  LedgerRole.reversal when entry.isInflow => -entry.amountMinor,
  _ => 0,
};

/// The interest a loan repayment paid (audit PF-02): its interest part,
/// never more than its amount, when it is money out repaying a loan other
/// than Fuliza (whose charges are fees, see `FulizaLedger`); otherwise
/// zero. It is a financial cost (see [loanInterestOf]), posted under Loan
/// interest, and never comes off what is owed: only the rest of the
/// repayment, the principal, does.
int interestOf(LedgerEntry entry) {
  final part = entry.interestPartMinor;
  if (part == null || part <= 0 || !entry.isOutflow) return 0;
  if (entry.kind == TransactionKind.fulizaRepayment) return 0;
  if (roleOf(entry) != LedgerRole.debtRepayment) return 0;
  return part > entry.amountMinor ? entry.amountMinor : part;
}

/// What of [entry]'s interest part ([interestOf]) paid interest the
/// lender had added to the loan earlier (decision D-40): it came off what
/// is owed and is interest paid, money out, but never a second cost, since
/// the interest added counted as the cost. Zero unless the entry carries
/// it ([LedgerEntry.clearsAddedInterestMinor], set for totals by category);
/// the journal moves it to Borrowed with an adjustment entry of its own.
int clearedInterestOf(LedgerEntry entry) {
  final cleared = entry.clearsAddedInterestMinor;
  if (cleared == null || cleared <= 0) return 0;
  final interest = interestOf(entry);
  return cleared > interest ? interest : cleared;
}

/// Whether what [entry]'s journal entry posts to a category is loan
/// interest: filed under Loan interest, or a loan repayment's interest part.
bool postsLoanInterest(LedgerEntry entry) => switch (roleOf(entry)) {
  LedgerRole.loanInterest || LedgerRole.debtRepayment => true,
  _ => false,
};

/// What [entry] adds to loan interest, a financial cost beside fees and
/// never ordinary spending (HX-35): a payment filed under Loan interest
/// (less interest given back), or the interest part of a loan repayment.
/// Each entry has one role, so interest counts once, however it was
/// recorded. What a lender added or what was paid by hand comes from the
/// journal's adjustments (`JournalBalances.adjustmentsIn`). A repayment's
/// interest that paid interest the lender had added is no cost again
/// ([clearedInterestOf], D-40).
int loanInterestOf(LedgerEntry entry) => switch (roleOf(entry)) {
  LedgerRole.loanInterest =>
    entry.isOutflow ? entry.amountMinor : -entry.amountMinor,
  LedgerRole.debtRepayment => interestOf(entry) - clearedInterestOf(entry),
  _ => 0,
};

/// Whether [entry] stands for interest a lender added to a loan (an
/// interest adjustment read on no account): a cost, but no money moved
/// (D-40).
bool isCapitalisedInterest(LedgerEntry entry) =>
    entry.isInterestAdjustment && roleOf(entry) == LedgerRole.loanInterest;

/// What [entry] adds to income as it reads alone: its amount when it is
/// income, less money given back (a reversal going out), otherwise zero.
int incomeOf(LedgerEntry entry) => switch (roleOf(entry)) {
  LedgerRole.income when entry.isInflow => entry.amountMinor,
  LedgerRole.reversal when entry.isOutflow => -entry.amountMinor,
  _ => 0,
};

/// Whether [entry] is money moved into the person's own savings: an own
/// transfer out under a savings category, such as one into a savings
/// account of theirs (see `TransactionsRepository.ledgerEntries`) or a
/// payment to M-Shwari they said went to an account of their own. It is
/// still an own transfer, never spending, but it counts as saved, as it did
/// before it was matched, so a planned Savings line is met by it.
bool isSavedByTransfer(LedgerEntry entry) =>
    entry.isOutflow &&
    entry.categoryType == CategoryType.savings &&
    roleOf(entry) == LedgerRole.ownTransfer;

/// What [entry] adds to saving as money moved into savings
/// ([isSavedByTransfer]), otherwise zero. A SACCO payment's loan part left
/// the SACCO again to repay its loan, and counts as debt repayment instead.
int savedByTransferOf(LedgerEntry entry) {
  if (!isSavedByTransfer(entry)) return 0;
  final saved = entry.amountMinor - (entry.loanPartMinor ?? 0);
  return saved < 0 ? 0 : saved;
}

/// Whether [entry] is money in that counted as income before unfiled money
/// in waited for review (audit PF-01, PF-09; in business spaces too since
/// the owner's decision of 26 December 2026, D15): payday still finds a
/// salary nobody filed, as it always did.
bool isUnfiledIncome(LedgerEntry entry) =>
    entry.isInflow &&
    entry.categoryType == null &&
    !(entry.kind == TransactionKind.received && entry.payeeId == null) &&
    roleOf(entry) == LedgerRole.awaitingPayee;

/// Whether Activity should ask the user to name this entry's payee.
///
/// Only person-to-person money with no payee yet; own transfers never ask.
bool needsPayeeName(LedgerEntry entry) =>
    entry.payeeId == null &&
    entry.transferPairId == null &&
    entry.transferAccountId == null &&
    entry.categoryType == null &&
    (entry.kind == TransactionKind.received ||
        entry.kind == TransactionKind.sent);
