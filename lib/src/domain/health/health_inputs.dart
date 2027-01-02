import '../../core/money/money.dart';
import '../books/journal_balances.dart';
import '../enums.dart';
import '../insights/leakage.dart';
import '../ledger/ledger_entry.dart';
import '../ledger/ledger_totals.dart';
import '../plan/bill_placements.dart';
import '../plan/month_plan.dart';
import '../plan/plan_payment.dart';
import '../time/calendar.dart';

/// The month's measures behind the Financial Health Index, in integer minor
/// units and counts.
class HealthInputs {
  const HealthInputs({
    required this.month,
    this.incomeMinor = 0,
    this.spendingMinor = 0,
    this.billsDue = 0,
    this.billsPaidOnTime = 0,
    this.essentialsMinor = 0,
    this.savingsBalanceMinor = 0,
    this.savedMinor = 0,
    this.debtPaymentsMinor = 0,
    this.overdraftDays = 0,
    this.leakageMinor = 0,
    this.plannedCategories = 0,
    this.categoriesWithinBudget = 0,
  });

  /// Works out [plan]'s month from the ledger.
  ///
  /// [history] should start before the month so Fuliza fees are split out
  /// correctly. [savingsBalanceMinor] is what the user holds in savings
  /// accounts at the end of the month (or at [asOf]). Only bills due on or
  /// before [asOf], which defaults to the month's last day, are judged.
  ///
  /// - Spending is spending plus fees; tax, savings and debt payments are
  ///   judged by their own indicators.
  /// - A bill is a recurring line in a bill category
  ///   ([MonthPlan.isBillCategory]); it is on time when the category's
  ///   payments up to and including its due date cover it, in the same order
  ///   [MonthReview] pays lines. Payments made in the month before do not
  ///   count.
  /// - Essentials are the month's planned expense, debt and tax lines, or,
  ///   with no plan, the actual spending, fees, tax and debt payments.
  /// - Overdraft days are days with at least one Fuliza draw; none while
  ///   the [journal] does not show Fuliza.
  /// - Leakage is confirmed leakage from [leakageAssessments] only; fees and
  ///   Fuliza charges are financial costs, not leakage, and equals Insights'
  ///   leakage total.
  ///
  /// With the space's [journal], fees count Fuliza charges as the journal has
  /// them (access fees, daily charges, and charges only the balances show),
  /// the same as Insights.
  /// - Plan adherence covers expense categories with a planned amount; one is
  ///   within budget when its actual is no more than planned.
  ///
  /// The month's [totals] and budget actuals ([review]) are the query
  /// layer's where given, as the app reads them (doc 20 §7): the same
  /// figures Home, Insights and Plan show.
  factory HealthInputs.forMonth({
    required MonthPlan plan,
    required Iterable<LedgerEntry> history,
    int savingsBalanceMinor = 0,
    CalendarDate? asOf,
    String? currency,
    JournalBalances? journal,
    Iterable<LeakageAssessment> leakageAssessments = const [],
    Iterable<MarkedPaidBill> markedPaid = const [],
    Set<int> heldOut = const {},
    BillPlacements placed = BillPlacements.none,
    LedgerTotals? totals,
    MonthReview? review,
  }) {
    currency ??= BaseCurrency.code;
    final month = plan.month;
    final entries = history.where((e) => e.currency == currency).toList();
    totals ??= LedgerTotals.of(
      entries,
      from: month.startInstant,
      to: month.endInstant,
      currency: currency,
      journal: journal,
    );
    final inMonth = entries.where((e) => month.contains(e.date)).toList();
    review ??= MonthReview.of(
      plan,
      inMonth,
      currency: currency,
      journal: journal,
      markedPaidMinor: markedPaidTotals(markedPaid),
      heldOut: heldOut,
      placements: placed.withMarks(markedPaid),
    );
    final judgedTo = asOf ?? month.lastDay;

    // Fees from the journal when there is one, so Fuliza charges match
    // Insights; otherwise the ledger's own fee totals.
    final LeakageBreakdown? breakdown = journal == null
        ? null
        : LeakageBreakdown.of(
            entries,
            from: month.startInstant,
            to: month.endInstant,
            currency: currency,
            journal: journal,
            assessments: leakageAssessments,
          );
    // Financial costs as they went out, as Home counts money out: loan
    // interest as it was paid, never interest a lender only added to a
    // loan (D-40, HX-35).
    final feesMinor = breakdown == null
        ? totals.moneyOutMinor - totals.spendingMinor
        : breakdown.feesMinor +
              breakdown.fulizaMinor +
              totals.interestPaidMinor;

    final bills = _billsOnTime(
      plan,
      inMonth,
      judgedTo,
      currency,
      journal,
      markedPaid,
      heldOut,
      placed,
      {for (final e in entries) e.id: e.date},
    );

    final byType = plan.plannedByType;
    var essentials =
        (byType[CategoryType.expense] ?? 0) +
        (byType[CategoryType.debt] ?? 0) +
        (byType[CategoryType.tax] ?? 0);
    if (essentials == 0) {
      essentials =
          totals.spendingMinor +
          feesMinor +
          totals.taxMinor +
          totals.debtRepaymentMinor;
    }

    // Not tracking Fuliza, the person is not scored or told about it.
    final overdraftDays = journal?.fulizaShown == false
        ? 0
        : {
            for (final e in inMonth)
              if (e.kind == TransactionKind.fulizaDraw) e.date,
          }.length;

    // Confirmed leakage only: fees are financial costs, and a payee's leak
    // type no longer makes a payment leakage (12-leakage-rules.md).
    final leakage =
        (breakdown ??
                LeakageBreakdown.of(
                  entries,
                  from: month.startInstant,
                  to: month.endInstant,
                  currency: currency,
                  assessments: leakageAssessments,
                ))
            .totalMinor;

    var planned = 0;
    var within = 0;
    for (final c in review.categories) {
      if (c.plannedMinor <= 0 ||
          plan.categories[c.categoryId]?.type != CategoryType.expense) {
        continue;
      }
      planned++;
      if (c.actualMinor <= c.plannedMinor) within++;
    }

    return HealthInputs(
      month: month,
      incomeMinor: totals.incomeMinor,
      spendingMinor: totals.spendingMinor + feesMinor,
      billsDue: bills.due,
      billsPaidOnTime: bills.onTime,
      essentialsMinor: essentials,
      savingsBalanceMinor: savingsBalanceMinor,
      savedMinor: totals.savingMinor,
      debtPaymentsMinor: totals.debtRepaymentMinor,
      overdraftDays: overdraftDays,
      leakageMinor: leakage,
      plannedCategories: planned,
      categoriesWithinBudget: within,
    );
  }

  final YearMonth month;
  final int incomeMinor;
  final int spendingMinor;
  final int billsDue;
  final int billsPaidOnTime;

  /// One month of essential outgoings.
  final int essentialsMinor;
  final int savingsBalanceMinor;

  /// Put into savings during the month.
  final int savedMinor;
  final int debtPaymentsMinor;
  final int overdraftDays;
  final int leakageMinor;
  final int plannedCategories;
  final int categoriesWithinBudget;
}

({int due, int onTime}) _billsOnTime(
  MonthPlan plan,
  List<LedgerEntry> inMonth,
  CalendarDate judgedTo,
  String currency,
  JournalBalances? journal,
  Iterable<MarkedPaidBill> markedPaid,
  Set<int> heldOut,
  BillPlacements placed,
  Map<int, CalendarDate> paidOn,
) {
  final byDueDate = <CalendarDate, List<PlanLine>>{};
  for (final line in plan.outgoingLines) {
    final due = line.dueDate;
    if (line.source != PlanLineSource.recurring ||
        due == null ||
        due.isAfter(judgedTo) ||
        !plan.isBillCategory(line.categoryId)) {
      continue;
    }
    (byDueDate[due] ??= []).add(line);
  }

  var due = 0;
  var onTime = 0;
  for (final MapEntry(key: date, value: lines) in byDueDate.entries) {
    final review = MonthReview.of(
      plan,
      inMonth.where((e) => !e.date.isAfter(date)),
      currency: currency,
      journal: journal,
      // A bill marked paid by its due date was paid on time.
      markedPaidMinor: markedPaidTotals(markedPaid, upTo: date),
      heldOut: heldOut,
      // Placed by a payment made by the due date.
      placements: placed
          .onlyEntries((id) => !(paidOn[id]?.isAfter(date) ?? true))
          .withMarks(markedPaid, upTo: date),
    );
    final paid = Set<PlanLine>.identity()
      ..addAll([
        for (final c in review.categories)
          for (final l in c.lines)
            if (l.isPaid) l.line,
      ]);
    for (final line in lines) {
      due++;
      if (paid.contains(line)) onTime++;
    }
  }
  return (due: due, onTime: onTime);
}
