import '../../core/money/money.dart';
import '../books/book_account.dart';
import '../books/books.dart';
import '../books/journal_balances.dart';
import '../enums.dart';
import '../ledger/fuliza.dart';
import '../ledger/ledger_entry.dart';
import '../ledger/ledger_role.dart';
import 'leakage_assessment.dart';

export 'leakage_assessment.dart';

/// Leakage and financial costs in a period, in minor units.
///
/// Leakage is only what has been assessed (12-leakage-rules.md), plus
/// spending filed under a leakage category (Begging), which the person's
/// choice of that category confirms unless they dismiss it: the
/// [confirmedMinor] total counts, [potentialMinor] waits for review, and
/// dismissed assessments count for nothing. Ordinary financial costs
/// (transaction fees, bank or wallet charges, Fuliza charges, exchange
/// costs) are **not** leakage: they are reported apart in [feesMinor] and
/// [fulizaMinor] (11-financial-costs.md), and a payee's leak type no longer
/// makes a whole payment leakage. The [totalMinor] matches the Financial
/// Health Index's leakage measure.
class LeakageBreakdown {
  const LeakageBreakdown({
    this.feesMinor = 0,
    this.fulizaMinor = 0,
    this.loanInterestMinor = 0,
    this.fulizaShown = true,
    this.confirmedMinor = 0,
    this.confirmedByCategoryMinor = 0,
    this.potentialMinor = 0,
    this.dismissedCount = 0,
  });

  /// Costs and leakage for entries in [currency] whose time is in
  /// `[from, to)`.
  ///
  /// [history] should reach back before [from] so Fuliza repayments find
  /// their draws. Pass [fuliza] when it is already worked out for [history].
  ///
  /// With the space's [journal], Fuliza fees are its Fuliza charges: access
  /// fees, daily charges and what repayments took beyond what was owed,
  /// including those only the balances show. Without it they are the same
  /// charges from the walks the journal posts from ([FulizaLedger]). While the [journal] does not show
  /// Fuliza, its charges are fees like any other and Fuliza is not named.
  ///
  /// [assessments] are the space's leakage assessments; those in [currency]
  /// and the period count once per component (12 §5.1), capped at the
  /// component's recognised amount.
  factory LeakageBreakdown.of(
    Iterable<LedgerEntry> history, {
    required DateTime from,
    required DateTime to,
    String? currency,
    FulizaLedger? fuliza,
    JournalBalances? journal,
    Iterable<LeakageAssessment> assessments = const [],
  }) {
    currency ??= BaseCurrency.code;
    final all = history.where((e) => e.currency == currency);
    final ledger = fuliza ?? FulizaLedger.of(all);
    var fees = 0;
    var fulizaFees = 0;
    var interest = 0;
    for (final entry in all) {
      if (entry.occurredAt.isBefore(from) || !entry.occurredAt.isBefore(to)) {
        continue;
      }
      // A draw's access fee is a Fuliza charge, as the journal posts it.
      if (entry.kind != TransactionKind.fulizaDraw) {
        fees += feeOf(entry);
      } else if (journal == null && roleOf(entry) != LedgerRole.leftOut) {
        fulizaFees += ledger.chargesWith(entry);
      }
      // What an own transfer across currencies cost to exchange.
      fees += entry.exchangeCostMinor ?? 0;
      // Loan interest incurred, however it was recorded (HX-35), once:
      // with the journal, interest paid by hand is read from it below, so
      // its stand-in on no account is not counted here as well.
      if (journal == null || !entry.isHandPaymentInterest) {
        interest += loanInterestOf(entry);
      }
      switch (roleOf(entry)) {
        case LedgerRole.fee:
          fees += entry.amountMinor;
        case LedgerRole.feeRefund:
          fees -= entry.amountMinor;
        case LedgerRole.debtRepayment:
          if (journal == null) fulizaFees += ledger.feeOf(entry);
        case LedgerRole.spending ||
            LedgerRole.income ||
            LedgerRole.tax ||
            LedgerRole.ownTransfer ||
            LedgerRole.borrowing ||
            LedgerRole.saving ||
            LedgerRole.loanInterest ||
            LedgerRole.awaitingPayee ||
            LedgerRole.correction ||
            LedgerRole.betweenSpaces ||
            LedgerRole.lending ||
            LedgerRole.reversal ||
            LedgerRole.leftOut:
          break;
      }
    }
    // Daily charges post on the days they accrued, with no entry.
    if (journal == null) fulizaFees += ledger.dailyChargesIn(from, to);
    if (journal != null) {
      fulizaFees = journal.flowOf(
        BookAccount.fulizaCharges,
        currency: currency,
        from: from,
        to: to,
      );
    }
    var confirmed = 0;
    var potential = 0;
    var dismissed = 0;
    var byCategory = 0;
    final seen = <(int, LeakageComponent, int?)>{};
    // An assessment of the whole transaction (including a dismissal) wins
    // over the category's standing choice below.
    final assessedWhole = {
      for (final a in assessments)
        if (a.component == LeakageComponent.whole && a.partPosition == null)
          a.transactionId,
    };
    final implied = [
      for (final entry in all)
        if (entry.inLeakageCategory &&
            !entry.occurredAt.isBefore(from) &&
            entry.occurredAt.isBefore(to) &&
            !assessedWhole.contains(entry.id) &&
            _outlayOf(entry) > 0)
          LeakageAssessment(
            transactionId: entry.id,
            component: LeakageComponent.whole,
            amountMinor: _outlayOf(entry),
            recognisedMinor: _outlayOf(entry),
            state: LeakageState.confirmed,
            occurredAt: entry.occurredAt,
            currency: currency,
            rules: const [beggingCategoryRule],
          ),
    ];
    for (final a in implied) {
      if (seen.add(a.key)) byCategory += a.countedMinor;
    }
    confirmed += byCategory;
    for (final a in assessments) {
      if (a.currency != currency ||
          a.occurredAt.isBefore(from) ||
          !a.occurredAt.isBefore(to) ||
          !seen.add(a.key)) {
        continue;
      }
      switch (a.state) {
        case LeakageState.confirmed:
          confirmed += a.countedMinor;
        case LeakageState.potential:
          potential += a.countedMinor;
        case LeakageState.dismissed:
          dismissed++;
      }
    }
    // Interest paid by hand, from money outside the books.
    interest +=
        journal
            ?.adjustmentsIn(
              currency: currency,
              from: from,
              to: to,
              sources: const {JournalSource.handPayment},
            )
            .loanInterestMinor ??
        0;
    final shown = journal?.fulizaShown ?? true;
    return LeakageBreakdown(
      feesMinor: shown ? fees : fees + fulizaFees,
      fulizaMinor: shown ? fulizaFees : 0,
      loanInterestMinor: interest,
      fulizaShown: shown,
      confirmedMinor: confirmed,
      confirmedByCategoryMinor: byCategory,
      potentialMinor: potential,
      dismissedCount: dismissed,
    );
  }

  /// Transaction costs, bank or wallet charges and exchange costs, other
  /// than Fuliza fees. A financial cost, not leakage.
  final int feesMinor;

  /// What Fuliza charged (see [LeakageBreakdown.of]). A borrowing cost, not
  /// leakage.
  final int fulizaMinor;

  /// Whether Fuliza fees are a group of their own; when not, they are in
  /// [feesMinor].
  final bool fulizaShown;

  /// Leakage the user confirmed (or marked directly).
  final int confirmedMinor;

  /// The part of [confirmedMinor] confirmed by the person's standing
  /// choice of a leakage category (Begging), reason [beggingCategoryRule].
  /// Dismissing one transaction takes it out.
  final int confirmedByCategoryMinor;

  /// Leakage a rule suggested, waiting for review. Not in [totalMinor].
  final int potentialMinor;

  /// How many assessments in the period the user dismissed.
  final int dismissedCount;

  /// Leakage that counts: confirmed only.
  int get totalMinor => confirmedMinor;

  /// Loan interest incurred in the period, however it was recorded
  /// (HX-35): a financial cost, never ordinary spending, and never leakage
  /// unless the person files it under a leakage category. Interest a
  /// lender added counts when it was added; a repayment's interest that
  /// later paid it is not counted again (D-40).
  final int loanInterestMinor;

  /// Financial costs in the period: fees, Fuliza fees and loan interest.
  int get costsMinor => feesMinor + fulizaMinor + loanInterestMinor;

  /// Leakage by state, in the order Insights lists them.
  List<LeakageGroup> get groups => [
    LeakageGroup('Confirmed', confirmedMinor),
    LeakageGroup('Potential', potentialMinor),
  ];

  /// Financial costs by type, in the order Insights lists them.
  List<LeakageGroup> get costGroups => [
    LeakageGroup('Fees', feesMinor),
    if (fulizaShown) LeakageGroup('Fuliza fees', fulizaMinor),
    if (loanInterestMinor != 0)
      LeakageGroup('Loan interest', loanInterestMinor),
  ];
}

/// What [entry] cost as leakage would count it: its spending, or its loan
/// interest, which is leakage only when the person deems it avoidable by
/// filing it under a leakage category (HX-35).
int _outlayOf(LedgerEntry entry) => spendingOf(entry) + loanInterestOf(entry);

/// Why spending filed under Begging is confirmed leakage without review:
/// the person's established choice of that category (owner, 2026-12-16).
const beggingCategoryRule = 'Begging category';

/// One line of a [LeakageBreakdown].
class LeakageGroup {
  const LeakageGroup(this.label, this.amountMinor);

  final String label;
  final int amountMinor;
}

/// [part] as a share of [whole] in basis points, or null when [whole] is not
/// positive.
int? shareBasisPoints(int part, int whole) =>
    whole <= 0 ? null : part * 10000 ~/ whole;

/// Basis points as a whole percentage, rounded half up: 1,750 is "18%".
String percentLabel(int basisPoints) => '${(basisPoints + 50) ~/ 100}%';
