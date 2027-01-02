import '../../core/money/money.dart';
import '../books/journal_balances.dart';
import '../time/calendar.dart';
import 'fuliza.dart';
import 'ledger_entry.dart';
import 'ledger_role.dart';

/// Honest totals for a period: own transfers, borrowing and money awaiting a
/// payee name never count as income or spending.
class LedgerTotals {
  const LedgerTotals({
    this.incomeMinor = 0,
    this.spendingMinor = 0,
    this.feesMinor = 0,
    this.loanInterestMinor = 0,
    this.capitalisedInterestMinor = 0,
    this.capitalisedInterestPaidMinor = 0,
    this.taxMinor = 0,
    this.savingMinor = 0,
    this.debtRepaymentMinor = 0,
    this.borrowingMinor = 0,
    this.ownTransferMinor = 0,
    this.awaitingPayeeMinor = 0,
    this.moneyInMinor = 0,
  });

  /// Totals for entries in [currency] whose time is in `[from, to)`.
  ///
  /// [history] should reach back before [from] so Fuliza repayments can be
  /// matched to earlier draws. Fees include charges, the transaction cost on
  /// every entry (own transfers too, since moving money still costs), what
  /// an own transfer across currencies cost to exchange (on the day the
  /// money arrived; a gain lowers fees) and the fee share of Fuliza
  /// repayments; the rest of a repayment counts as debt repayment. Own
  /// transfers are counted once, by their outflow half; one that moved
  /// money into savings (see [isSavedByTransfer]) counts as saving instead.
  ///
  /// With the space's [journal] (decision 0018, stage 4), what each entry
  /// earned, spent, paid in fees and tax and saved is read from the
  /// postings of its journal entry ([JournalBalances.partsOf]), so these
  /// totals are the journal's: Fuliza charged once, when it charges, as
  /// the balances show it; what a transfer lost on the way as its fee; a
  /// customer paying what they owe as money owed coming in rather than
  /// income again. Which entries count, and money in, own transfers,
  /// borrowing, what came off a debt and money awaiting a name, still
  /// follow [history]; an entry the journal has not posted counts as it
  /// reads alone.
  ///
  /// A closed month keeps its totals (B5): what the journal reads is what
  /// was posted in the period, by entry date ([JournalBalances.partsIn]).
  /// An edit to a closed month's transaction posts in the open month, so
  /// it counts there, for a transaction in [history] from before [from].
  factory LedgerTotals.of(
    Iterable<LedgerEntry> history, {
    required DateTime from,
    required DateTime to,
    String? currency,
    JournalBalances? journal,
  }) {
    currency ??= BaseCurrency.code;
    final all = history.where((e) => e.currency == currency).toList();
    final fuliza = fulizaLedgerOf(all, journal);
    final tally = _Tally(fuliza, journal, (from, to));
    for (final entry in all) {
      if (entry.occurredAt.isBefore(from) || !entry.occurredAt.isBefore(to)) {
        // A closed month's transaction, or an edit to one, posted in this
        // period.
        if (journal != null && journal.isPostedApart(entry)) {
          tally.addPosted(journal.partsIn(entry, from: from, to: to), entry);
        }
        continue;
      }
      tally.add(entry);
    }
    // Daily Fuliza charges post on their own days, not with an entry.
    tally.fees +=
        journal?.fulizaChargesApartIn(currency: currency, from: from, to: to) ??
        fuliza.dailyChargesIn(from, to);
    return tally.totals;
  }

  /// Totals for each day of [entries] in [currency], by the same rules as
  /// [LedgerTotals.of], in one pass. [history] is everything else known,
  /// so Fuliza repayments can be matched to earlier draws; only [entries]
  /// are counted. A day appears only when one of [entries] is on it. Daily
  /// Fuliza charges the journal posts on their own days belong to no entry,
  /// so a day's totals leave them out; [LedgerTotals.of] counts them.
  static Map<CalendarDate, LedgerTotals> byDay(
    Iterable<LedgerEntry> entries, {
    Iterable<LedgerEntry> history = const [],
    String? currency,
    JournalBalances? journal,
  }) {
    currency ??= BaseCurrency.code;
    final counted = [
      for (final e in entries)
        if (e.currency == currency) e,
    ];
    final ids = {for (final e in counted) e.id};
    final fuliza = fulizaLedgerOf([
      for (final e in history)
        if (e.currency == currency && !ids.contains(e.id)) e,
      ...counted,
    ], journal);
    final days = <CalendarDate, _Tally>{};
    for (final entry in counted) {
      days
          .putIfAbsent(
            CalendarDate.of(entry.occurredAt),
            () => _Tally(fuliza, journal),
          )
          .add(entry);
    }
    return {
      for (final MapEntry(:key, :value) in days.entries) key: value.totals,
    };
  }

  /// These totals with what [posted] adds: the journal's postings of
  /// records that are no transaction, such as its adjustment entries
  /// (`JournalBalances.adjustmentsIn`, DB-16). They move no account the
  /// app keeps, so money in, own moves and borrowing stay as they are.
  /// Interest a lender added is a cost and no money out; a repayment's
  /// interest that paid it is money out and no cost again (D-40).
  LedgerTotals plus(PostedParts posted) => LedgerTotals(
    incomeMinor: incomeMinor + posted.incomeMinor,
    spendingMinor: spendingMinor + posted.spendingMinor,
    feesMinor: feesMinor + posted.allFeesMinor + posted.loanInterestMinor,
    loanInterestMinor: loanInterestMinor + posted.loanInterestMinor,
    capitalisedInterestMinor:
        capitalisedInterestMinor + posted.capitalisedInterestMinor,
    capitalisedInterestPaidMinor:
        capitalisedInterestPaidMinor + posted.capitalisedInterestPaidMinor,
    taxMinor: taxMinor + posted.taxMinor,
    savingMinor: savingMinor + posted.savingMinor,
    debtRepaymentMinor: debtRepaymentMinor,
    borrowingMinor: borrowingMinor,
    ownTransferMinor: ownTransferMinor,
    awaitingPayeeMinor: awaitingPayeeMinor,
    moneyInMinor: moneyInMinor,
  );

  @override
  bool operator ==(Object other) =>
      other is LedgerTotals &&
      other.incomeMinor == incomeMinor &&
      other.spendingMinor == spendingMinor &&
      other.feesMinor == feesMinor &&
      other.loanInterestMinor == loanInterestMinor &&
      other.capitalisedInterestMinor == capitalisedInterestMinor &&
      other.capitalisedInterestPaidMinor == capitalisedInterestPaidMinor &&
      other.taxMinor == taxMinor &&
      other.savingMinor == savingMinor &&
      other.debtRepaymentMinor == debtRepaymentMinor &&
      other.borrowingMinor == borrowingMinor &&
      other.ownTransferMinor == ownTransferMinor &&
      other.awaitingPayeeMinor == awaitingPayeeMinor &&
      other.moneyInMinor == moneyInMinor;

  @override
  int get hashCode => Object.hash(
    incomeMinor,
    spendingMinor,
    feesMinor,
    loanInterestMinor,
    capitalisedInterestMinor,
    capitalisedInterestPaidMinor,
    taxMinor,
    savingMinor,
    debtRepaymentMinor,
    borrowingMinor,
    ownTransferMinor,
    awaitingPayeeMinor,
    moneyInMinor,
  );

  @override
  String toString() =>
      'LedgerTotals(income: $incomeMinor, moneyIn: $moneyInMinor, '
      'spending: $spendingMinor, fees: $feesMinor, '
      'loanInterest: $loanInterestMinor, '
      'capitalisedInterest: $capitalisedInterestMinor, '
      'capitalisedInterestPaid: $capitalisedInterestPaidMinor, '
      'tax: $taxMinor, '
      'saving: $savingMinor)';

  final int incomeMinor;

  /// Ordinary spending net of refunds. Excludes fees, loan interest, tax,
  /// savings and debt payments.
  final int spendingMinor;

  /// Financial costs: every fee and charge, Fuliza's included, and loan
  /// interest incurred however it was recorded (HX-35), counted once.
  /// Money out counts what of it was paid ([moneyOutMinor], D-40).
  final int feesMinor;

  /// The loan interest incurred in [feesMinor], a financial cost: a
  /// payment filed under Loan interest, a repayment's interest part beyond
  /// interest the lender had already added, interest paid by hand, and
  /// interest a lender added ([capitalisedInterestMinor]).
  final int loanInterestMinor;

  /// Of [loanInterestMinor], interest a lender added to a loan in the
  /// period (capitalised, D-40): what is owed rose and it is a cost, but no
  /// money moved, so it is never money out.
  final int capitalisedInterestMinor;

  /// Interest paid in the period that the lender had added earlier
  /// (D-40): a repayment's interest part that cleared capitalised
  /// interest. Money out, and off what is owed, but no cost: the interest
  /// added already counted. Not in [loanInterestMinor].
  final int capitalisedInterestPaidMinor;

  /// Loan interest incurred: [loanInterestMinor], the financial cost.
  int get interestIncurredMinor => loanInterestMinor;

  /// Loan interest paid in the period, money that left (D-40): interest
  /// incurred less what a lender added without money moving, and interest
  /// paid off what a lender had added earlier.
  int get interestPaidMinor =>
      loanInterestMinor -
      capitalisedInterestMinor +
      capitalisedInterestPaidMinor;

  /// Money out, the figure Home, Insights, Health and the year show:
  /// spending and financial costs, with loan interest as it was paid, not
  /// as it was added to a loan (D-40).
  int get moneyOutMinor =>
      spendingMinor +
      feesMinor -
      capitalisedInterestMinor +
      capitalisedInterestPaidMinor;

  /// Fees and charges alone, without loan interest: what a "fees" label
  /// shows. [feesMinor] is these and loan interest together.
  int get feesOnlyMinor => feesMinor - loanInterestMinor;
  final int taxMinor;

  /// Money put into savings: paid to a savings payee, or moved into one of
  /// the person's own savings accounts.
  final int savingMinor;

  /// Principal repaid on debts: repayments less the Fuliza fee share and
  /// their interest parts. Interest a repayment paid off what a lender had
  /// added also came off the debt, but it is interest paid
  /// ([capitalisedInterestPaidMinor]), never principal (D-40).
  final int debtRepaymentMinor;
  final int borrowingMinor;

  /// Moves between the person's own accounts, other than into savings.
  final int ownTransferMinor;

  /// Received from people not yet named; neutral until they are.
  final int awaitingPayeeMinor;

  /// Money in: all the money that arrived ([isMoneyArrived]), income and
  /// money from people not named yet. What every "money in" figure shows
  /// (Home, Activity, Insights, week by week, Ask); [incomeMinor] stays the
  /// income that ratios, tax and profit use.
  final int moneyInMinor;
}

/// What [entry] adds to money in, the figure Home, Insights and every
/// "money in" show: Home's definition, money that arrived (income and
/// money from someone not named yet, [isMoneyArrived]). Which entries
/// count follows the record; how much follows [posted], the entry's
/// journal postings, where there are any (DB-26, DB-27): its income, and
/// what it paid off money owed to the space (a customer's debt, a receipt
/// linked to an invoice). Money from someone not named yet waits in Not
/// yet sorted, which other lines share, so it counts as it arrived.
/// Without [posted], as the entry reads alone ([moneyInOf]).
int arrivedOf(LedgerEntry entry, PostedParts? posted) {
  if (posted == null || !entry.isInflow) return moneyInOf(entry);
  return switch (roleOf(entry)) {
    LedgerRole.income => posted.incomeMinor + posted.collectedMinor,
    LedgerRole.awaitingPayee => entry.amountMinor,
    _ => 0,
  };
}

/// What [entry] adds to spending: its journal entry's posted spending
/// where [journal] posted it, otherwise as it reads alone ([spendingOf]).
int postedSpendingOf(LedgerEntry entry, JournalBalances? journal) =>
    journal?.partsOf(entry)?.spendingMinor ?? spendingOf(entry);

/// Fuliza's draws, repayments and charges in [all]. What came off Fuliza
/// owed is read from the [journal]'s postings when there is one, so a
/// repayment M-Pesa made from money coming in, with no message, counts
/// like one with a message (audit D5); without one, from the walks of the
/// M-Pesa wallets the journal posts from ([FulizaLedger.of]).
FulizaLedger fulizaLedgerOf(List<LedgerEntry> all, JournalBalances? journal) {
  if (journal == null) return FulizaLedger.of(all);
  return FulizaLedger.of(
    all,
    repaid: {
      for (final e in all)
        if (!e.isCorrection)
          if (journal.partsOf(e)?.fulizaRepaidMinor case final paid?
              when paid > 0)
            e.id: paid,
    },
  );
}

/// Running totals, entry by entry, by the rules of [LedgerTotals.of].
class _Tally {
  _Tally(this.fuliza, this.journal, [this.period]);

  final FulizaLedger fuliza;
  final JournalBalances? journal;

  /// The period whose postings count, by entry date; every posting of an
  /// entry without one.
  final (DateTime, DateTime)? period;

  /// What [entry] posted: in [period] when there is one.
  PostedParts? _posted(LedgerEntry entry) => switch (period) {
    (final from, final to) => journal?.partsIn(entry, from: from, to: to),
    null => journal?.partsOf(entry),
  };

  /// Adds what [entry] posted, or an entry outside the period posted in
  /// it. Loan interest posts to its category, an expense, as the books
  /// keep it; here it is a financial cost, counted in fees and never in
  /// spending (HX-35). A repayment posts only its interest as spending.
  void addPosted(PostedParts? posted, [LedgerEntry? entry]) {
    if (posted == null) return;
    final interest =
        posted.loanInterestMinor +
        (entry != null && postsLoanInterest(entry) ? posted.spendingMinor : 0);
    income += posted.incomeMinor;
    spending += posted.spendingMinor - (interest - posted.loanInterestMinor);
    fees += posted.allFeesMinor + interest;
    loanInterest += interest;
    tax += posted.taxMinor;
    saving += posted.savingMinor;
  }

  var income = 0;
  var spending = 0;
  var fees = 0;
  var loanInterest = 0;
  var capitalised = 0;
  var capitalisedPaid = 0;
  var tax = 0;
  var saving = 0;
  var repayment = 0;
  var borrowing = 0;
  var transfers = 0;
  var awaiting = 0;
  var arrived = 0;

  void add(LedgerEntry entry) {
    final amount = entry.amountMinor;
    arrived += arrivedOf(entry, _posted(entry));
    // Fuliza M-Pesa took from this entry's money, with no message of its
    // own (audit D5).
    repayment += fuliza.repaidFrom(entry);
    final role = roleOf(entry);
    if (_posted(entry) case final posted?) {
      addPosted(posted, entry);
      // What an exchange cost posts in its own entry, on the day the
      // money arrived, as the entry carries it.
      fees += entry.exchangeCostMinor ?? 0;
      switch (role) {
        // What came off what was borrowed: the journal counts Fuliza's
        // charges when they are charged, so they stay out.
        case LedgerRole.debtRepayment:
          repayment += fuliza.principalOf(entry) - interestOf(entry);
        case LedgerRole.borrowing:
          borrowing += amount;
        case LedgerRole.ownTransfer when isSavedByTransfer(entry):
          saving += savedByTransferOf(entry);
        case LedgerRole.ownTransfer when entry.isOutflow:
          transfers += amount;
        case LedgerRole.awaitingPayee:
          awaiting += amount;
        case _:
          break;
      }
      return;
    }
    fees += feeOf(entry) + (entry.exchangeCostMinor ?? 0);
    switch (role) {
      case LedgerRole.income:
        income += amount;
      case LedgerRole.spending:
        spending += amount;
      case LedgerRole.fee:
        fees += amount;
      // A charge given back takes off fees (HX-36).
      case LedgerRole.feeRefund:
        fees -= amount;
      // Money back from savings, or a tax refund, takes off (E6, E7).
      case LedgerRole.tax:
        tax += entry.isInflow ? -amount : amount;
      case LedgerRole.saving:
        saving += entry.isInflow ? -amount : amount;
      case LedgerRole.debtRepayment:
        // A loan's interest is a financial cost; only the principal is
        // repaid (HX-35). Interest that paid what the lender had added is
        // paid, not a second cost (D-40).
        final interest = interestOf(entry);
        final paidAdded = clearedInterestOf(entry);
        fees += interest - paidAdded + fuliza.feeOf(entry);
        loanInterest += interest - paidAdded;
        capitalisedPaid += paidAdded;
        repayment += fuliza.principalOf(entry) - interest;
      case LedgerRole.loanInterest:
        final interest = loanInterestOf(entry);
        fees += interest;
        loanInterest += interest;
        // Added to a loan by the lender: a cost, no money out (D-40).
        if (isCapitalisedInterest(entry)) capitalised += interest;
      case LedgerRole.borrowing:
        borrowing += amount;
      case LedgerRole.ownTransfer:
        if (isSavedByTransfer(entry)) {
          saving += savedByTransferOf(entry);
        } else if (entry.isOutflow) {
          transfers += amount;
        }
      case LedgerRole.awaitingPayee:
        awaiting += amount;
      case LedgerRole.correction ||
          LedgerRole.betweenSpaces ||
          LedgerRole.lending ||
          LedgerRole.leftOut:
        break;
      case LedgerRole.reversal:
        if (entry.isInflow) {
          spending -= amount;
        } else {
          income -= amount;
        }
    }
  }

  LedgerTotals get totals => LedgerTotals(
    incomeMinor: income,
    spendingMinor: spending,
    feesMinor: fees,
    loanInterestMinor: loanInterest,
    capitalisedInterestMinor: capitalised,
    capitalisedInterestPaidMinor: capitalisedPaid,
    taxMinor: tax,
    savingMinor: saving,
    debtRepaymentMinor: repayment,
    borrowingMinor: borrowing,
    ownTransferMinor: transfers,
    awaitingPayeeMinor: awaiting,
    moneyInMinor: arrived,
  );
}
