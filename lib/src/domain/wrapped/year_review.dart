import 'dart:math' as math;

import '../hours/hours.dart';
import '../ledger/ledger_entry.dart';
import '../ledger/ledger_queries.dart';
import '../spaces/space.dart';
import '../time/calendar.dart';
import 'year_figures.dart';
import 'year_ledger.dart';

/// The cards of "Your year", in the order they play.
enum WrapCard {
  intro,
  quiz,
  moneyIn,
  cashFlow,
  moneyType,
  places,
  person,
  rhythm,
  profit,
  work,
  invoices,
  costs,
  habits,
  businesses,
  share,
}

/// The year "Your year" is about on [today], or null outside the time it
/// shows: December for this year, January for the year before.
int? wrapYearOn(CalendarDate today) => switch (today.month) {
  12 => today.year,
  1 => today.year - 1,
  _ => null,
};

/// Whether "Your year" opens by itself on [today]: in December, once a
/// year, when the year has transactions.
bool wrapOpensItself(
  CalendarDate today, {
  required Set<int> seenYears,
  required bool hasTransactions,
}) => today.month == 12 && hasTransactions && !seenYears.contains(today.year);

/// A space a story can be about: Personal, or one that earns to make a
/// profit (a business, a rental, a farm).
typedef WrapSpace = ({String id, String name, SpaceKind kind});

/// Whether [kind] gets a story: Personal and the kinds that make a profit.
bool hasWrap(SpaceKind kind) => kind == SpaceKind.personal || kind.makesProfit;

/// An invoice as the invoices card counts it.
typedef WrapInvoice = ({
  CalendarDate issuedOn,
  CalendarDate? dueOn,
  int amountMinor,
  String currency,

  /// Who it was for, as typed on it.
  String client,

  /// The day it was paid in full; null while it is not.
  CalendarDate? paidOn,
});

/// When the invoices issued in a stretch were paid, as known at its end
/// ([asOf]): paid by the due date, paid after it, still unpaid after it,
/// not yet due, and those with no due date. An invoice with no due date is
/// never read as on time or late. Amounts stay in their own currencies.
class InvoiceTiming {
  const InvoiceTiming({
    required this.issued,
    required this.invoiced,
    required this.paidOnTime,
    required this.paidLate,
    required this.overdue,
    required this.notYetDue,
    required this.noDueDate,
    required this.averageDaysToPay,
  });

  factory InvoiceTiming.of(
    Iterable<WrapInvoice> invoices, {
    required CalendarDate from,
    required CalendarDate to,
  }) {
    final invoiced = <String, int>{};
    var issued = 0, onTime = 0, late = 0, overdue = 0, notDue = 0, noDue = 0;
    var payDays = 0, paid = 0;
    for (final i in invoices) {
      if (i.issuedOn.isBefore(from) || !i.issuedOn.isBefore(to)) continue;
      issued++;
      invoiced[i.currency] = (invoiced[i.currency] ?? 0) + i.amountMinor;
      // Paid by the end of the stretch; a later payment is after it.
      final paidOn = switch (i.paidOn) {
        final p? when p.isBefore(to) => p,
        _ => null,
      };
      if (paidOn != null) {
        paid++;
        payDays += i.issuedOn.daysUntil(paidOn);
      }
      final due = i.dueOn;
      if (due == null) {
        noDue++;
      } else if (paidOn != null) {
        paidOn.isAfter(due) ? late++ : onTime++;
      } else if (due.isBefore(to.addDays(-1))) {
        overdue++;
      } else {
        notDue++;
      }
    }
    return InvoiceTiming(
      issued: issued,
      invoiced: invoiced,
      paidOnTime: onTime,
      paidLate: late,
      overdue: overdue,
      notYetDue: notDue,
      noDueDate: noDue,
      averageDaysToPay: paid == 0 ? null : (payDays / paid).round(),
    );
  }

  /// Invoices issued in the stretch.
  final int issued;

  /// What they were for, by currency: never added across currencies.
  final Map<String, int> invoiced;
  final int paidOnTime;
  final int paidLate;

  /// Unpaid at the end of the stretch, past their due date.
  final int overdue;

  /// Unpaid at the end of the stretch, not yet due.
  final int notYetDue;
  final int noDueDate;

  /// Days from issue to payment in full, on average, for those paid by
  /// the end of the stretch; null with none.
  final int? averageDaysToPay;

  /// Invoices that were due by the end of the stretch: the ones on time or
  /// late is said of.
  int get due => paidOnTime + paidLate + overdue;
}

/// A space that earns to make a profit, over one stretch: its books'
/// revenue, costs and profit ([YearLedger.profitAndLoss], the Profit and
/// Loss report's), its operating cash in and out, what it borrowed and
/// repaid and the owner's own money (each apart, never in cash flow), what
/// customers owed and stock at the end, the days and hours worked, its
/// customers and invoices.
/// Consultants, shops and farms each show what they keep: a figure the
/// space has nothing of is left out, never shown as zero.
class BusinessYear {
  const BusinessYear({
    required this.name,
    required this.currency,
    required this.revenueMinor,
    required this.costsMinor,
    required this.profitBeforeMinor,
    required this.cashInMinor,
    required this.cashOutMinor,
    this.suppliersPaidMinor = 0,
    this.taxPaidMinor = 0,
    this.ownerMoneyInMinor = 0,
    this.ownerMoneyOutMinor = 0,
    this.borrowedMinor = 0,
    this.debtRepaidMinor = 0,
    required this.receivablesMinor,
    required this.stockMinor,
    required this.daysWorked,
    required this.minutes,
    required this.customers,
    required this.busiestProject,
    required this.busiestMinutes,
    required this.sales,
    required this.timing,
  });

  /// [name]'s stretch from [ledger] (read with `business`), [hours],
  /// [invoices] and [sales] made, over `[from, to)`. [before] is the same
  /// days a year before, when the records cover them all.
  factory BusinessYear.of(
    String name, {
    required YearLedger ledger,
    YearLedger? before,
    Iterable<HourEntry> hours = const [],
    Iterable<WrapInvoice> invoices = const [],
    int sales = 0,
    required CalendarDate from,
    required CalendarDate to,
  }) {
    bool inStretch(CalendarDate d) => !d.isBefore(from) && d.isBefore(to);
    final days = <CalendarDate>{};
    final customers = <String>{};
    final projects = <String, int>{};
    var minutes = 0;
    for (final h in hours) {
      if (!inStretch(h.day) || h.minutes <= 0) continue;
      days.add(h.day);
      customers.add(h.client.trim().toLowerCase());
      minutes += h.minutes;
      final project = h.project ?? h.client;
      projects[project] = (projects[project] ?? 0) + h.minutes;
    }
    for (final i in invoices) {
      if (inStretch(i.issuedOn) && i.client.trim().isNotEmpty) {
        customers.add(i.client.trim().toLowerCase());
      }
    }
    final busiest = projects.entries.fold<MapEntry<String, int>?>(
      null,
      (best, e) => best == null || e.value > best.value ? e : best,
    );
    final pnl = ledger.profitAndLoss;
    final cash = ledger.cashTotals;
    return BusinessYear(
      name: name,
      currency: ledger.currency,
      revenueMinor: pnl?.incomeMinor ?? 0,
      costsMinor: pnl?.costsMinor ?? 0,
      profitBeforeMinor: before?.profitAndLoss?.profitMinor,
      cashInMinor: cash?.moneyInMinor ?? 0,
      // What running the business paid out on a cash basis: spending
      // (stock bought for cash included), charges, tax and what settled
      // supplier bills (stock and costs bought on credit). Every part is
      // a figure of the shared query layer, read by [YearLedger]; only
      // the sum is made here. Debt repaid and the owner's own money are
      // apart ([debtRepaidMinor], [ownerMoneyOutMinor]).
      cashOutMinor: cash == null
          ? 0
          : cash.spendingMinor +
                cash.feesMinor +
                cash.taxMinor +
                ledger.suppliersPaidMinor,
      suppliersPaidMinor: ledger.suppliersPaidMinor,
      taxPaidMinor: cash?.taxMinor ?? 0,
      ownerMoneyInMinor: ledger.ownerInMinor,
      ownerMoneyOutMinor: ledger.ownerOutMinor,
      borrowedMinor: cash?.borrowingMinor ?? 0,
      // The totals file a supplier payment under debt repaid; it is
      // already in cash out ([suppliersPaidMinor]), so it is taken off
      // here to be shown once.
      debtRepaidMinor: cash == null
          ? 0
          : math.max(0, cash.debtRepaymentMinor - ledger.suppliersPaidMinor),
      receivablesMinor: ledger.receivablesMinor,
      stockMinor: ledger.stockMinor,
      daysWorked: days.length,
      minutes: minutes,
      customers: customers.length,
      busiestProject: busiest?.key,
      busiestMinutes: busiest?.value ?? 0,
      sales: sales,
      timing: InvoiceTiming.of(invoices, from: from, to: to),
    );
  }

  final String name;
  final String currency;

  /// Revenue on the books (accrual): what was earned, paid or not.
  final int revenueMinor;

  /// Costs on the books: what running the business cost.
  final int costsMinor;

  /// Profit the same days a year before; null with nothing to compare.
  final int? profitBeforeMinor;

  /// Money received, on a cash basis. Never borrowing ([borrowedMinor]) or
  /// the owner's own money ([ownerMoneyInMinor]).
  final int cashInMinor;

  /// Money out, on a cash basis: spending, charges, tax paid and what was
  /// paid to suppliers. Never debt repaid ([debtRepaidMinor]) or the
  /// owner's own money ([ownerMoneyOutMinor]).
  final int cashOutMinor;

  /// Of [cashOutMinor], what settled supplier bills (stock and costs
  /// bought on credit).
  final int suppliersPaidMinor;

  /// Of [cashOutMinor], tax paid.
  final int taxPaidMinor;

  /// The owner's own money put in (Put money in): never revenue or cash in.
  final int ownerMoneyInMinor;

  /// The owner's own money taken out (Paid yourself): never a cost or cash
  /// out.
  final int ownerMoneyOutMinor;

  /// Money borrowed, on a cash basis: owed back, never cash in or revenue.
  final int borrowedMinor;

  /// The principal of debt repayments, on a cash basis, other than what
  /// settled supplier bills ([suppliersPaidMinor], in cash out): never
  /// cash out or a cost.
  final int debtRepaidMinor;

  /// What customers owed at the end of the stretch.
  final int receivablesMinor;

  /// Stock on the books at the end of the stretch.
  final int stockMinor;
  final int daysWorked;
  final int minutes;

  /// Different customers billed or worked for.
  final int customers;
  final String? busiestProject;
  final int busiestMinutes;

  /// Sales recorded.
  final int sales;
  final InvoiceTiming timing;

  /// Profit on the books: revenue less costs, as the Profit and Loss
  /// report shows it.
  int get profitMinor => revenueMinor - costsMinor;

  /// Operating cash flow: cash in less cash out. Borrowing, debt repaid
  /// and the owner's own money are not in it.
  int get operatingCashFlowMinor => cashInMinor - cashOutMinor;

  /// Whether there is cash to show: operating cash, debt or owner money.
  bool get hasCash =>
      cashInMinor != 0 ||
      cashOutMinor != 0 ||
      borrowedMinor != 0 ||
      debtRepaidMinor != 0 ||
      ownerMoneyInMinor != 0 ||
      ownerMoneyOutMinor != 0;

  /// Whether there is anything to say.
  bool get hasNews =>
      revenueMinor != 0 ||
      costsMinor != 0 ||
      hasCash ||
      daysWorked > 0 ||
      timing.issued > 0 ||
      sales > 0;

  /// Whether there is work, customers or sales to show.
  bool get hasWork => daysWorked > 0 || customers > 0 || sales > 0;

  /// Profit's change on the year before in whole percent; null with
  /// nothing to compare.
  int? get profitChangePercent => percentChange(profitBeforeMinor, profitMinor);
}

/// Another space's year, as Personal's story lists it: its name and
/// profit on its own books, never added to Personal's figures. [profitMinor]
/// is null when the space could not be read.
typedef WrapBusinessLine = ({String name, String currency, int? profitMinor});

/// [now] against [before] in whole percent; null when [before] is null or
/// not above zero.
int? percentChange(int? before, int now) => before == null || before <= 0
    ? null
    : ((now - before) * 100 / before).round();

/// Something everyday the financial costs would have paid for.
typedef Everyday = ({int count, String what});

/// [minor] shillings as months of home internet (3,000 a month) or, under
/// that, plates of chips (150 each).
Everyday everydayOf(int minor) {
  const internet = 300000, chips = 15000;
  if (minor >= internet) {
    return (
      count: minor ~/ internet,
      what: 'months of home internet at KES 3,000',
    );
  }
  return (count: minor ~/ chips, what: 'plates of chips at KES 150');
}

/// [day] a year earlier: 29 February becomes 1 March.
CalendarDate yearBefore(CalendarDate day) =>
    CalendarDate(day.year - 1, day.month, day.day);

/// "Your year" for one space: from January 1 to today (or the whole year
/// once it is over), against the same days the year before only when the
/// records cover every day of both, with the business figures of a space that
/// makes a profit and, for Personal, its other spaces' profit each apart.
class YearReview {
  const YearReview({
    required this.year,
    required this.space,
    required this.now,
    this.before,
    this.beforeUncovered = false,
    this.beforeCoverage,
    this.business,
    this.businesses = const [],
    this.name,
  });

  /// [year] of [space] from [queries], the space's shared query layer.
  /// [history] is its records as the journal reads them, reaching back at
  /// least to December two years before; [parts] the same records with
  /// split payments by their parts. [businessIncomeMinor] is what the
  /// person's business spaces earned on their own books over the year and
  /// the same days the year before, for the spending personality alone.
  factory YearReview.read(
    LedgerQueries queries, {
    required List<LedgerEntry> history,
    List<LedgerEntry>? parts,
    required WrapSpace space,
    required int year,
    required CalendarDate today,
    String? currency,
    Map<int, String> categoryKeys = const {},
    ({int now, int before}) businessIncomeMinor = (now: 0, before: 0),
    Iterable<HourEntry> hours = const [],
    Iterable<WrapInvoice> invoices = const [],
    int sales = 0,
    List<WrapBusinessLine> businesses = const [],
    String? name,
  }) {
    final from = CalendarDate(year, 1, 1);
    final end = CalendarDate(year + 1, 1, 1);
    final to = today.isBefore(end) ? today.addDays(1) : end;
    final business = space.kind.makesProfit;
    final records = [
      for (final e in history)
        if (!e.isBalanceRecord) e.date,
    ];
    ({YearFigures figures, YearLedger ledger}) read(
      CalendarDate a,
      CalendarDate b,
      YearCoverage coverage,
      int businessIncome,
    ) {
      final ledger = YearLedger.read(
        queries,
        history,
        spaceId: space.id,
        from: a,
        to: b,
        currency: currency,
        business: business,
      );
      return (
        ledger: ledger,
        figures: YearFigures.of(
          parts ?? history,
          ledger: ledger,
          coverage: coverage,
          journal: queries.journal,
          businessIncomeMinor: businessIncome,
          categoryKeys: categoryKeys,
        ),
      );
    }

    final nowCoverage = YearCoverage.of(records, from: from, to: to);
    final now = read(from, to, nowCoverage, businessIncomeMinor.now);
    final lastFrom = yearBefore(from);
    final lastTo = yearBefore(to);
    final lastCoverage = YearCoverage.of(records, from: lastFrom, to: lastTo);
    final had = lastCoverage.monthsWithRecords > 0;
    // Compared only when both stretches are complete, so both cover the
    // same dates (HX-62): an incomplete year so far is not set against a
    // whole one, nor a whole one against part of the year before.
    final last = nowCoverage.complete && lastCoverage.complete
        ? read(lastFrom, lastTo, lastCoverage, businessIncomeMinor.before)
        : null;
    return YearReview(
      year: year,
      space: space,
      name: name,
      now: now.figures,
      before: last?.figures,
      beforeUncovered: had && last == null,
      beforeCoverage: had && last == null ? lastCoverage : null,
      business: business
          ? BusinessYear.of(
              space.name,
              ledger: now.ledger,
              before: last?.ledger,
              hours: hours,
              invoices: invoices,
              sales: sales,
              from: from,
              to: to,
            )
          : null,
      businesses: businesses,
    );
  }

  final int year;
  final String? name;
  final WrapSpace space;
  final YearFigures now;

  /// The same days a year before; null unless the records cover every day
  /// of both stretches (see [beforeUncovered]).
  final YearFigures? before;

  /// Whether there are records the year before but the two stretches do
  /// not both cover every day, so nothing is compared with them.
  final bool beforeUncovered;

  /// What the records cover of the same days a year before, when they are
  /// not compared ([beforeUncovered]): for the note that says why.
  final YearCoverage? beforeCoverage;

  /// The space's business figures, when it makes a profit.
  final BusinessYear? business;

  /// Personal's other spaces, each on its own books.
  final List<WrapBusinessLine> businesses;

  bool get isBusiness => business != null;

  /// Whether the year is still going: the story runs to today.
  bool get soFar => now.to.isBefore(CalendarDate(year + 1, 1, 1));

  bool get isEmpty => now.transactions == 0;

  /// The cards worth showing: those with nothing to say are left out.
  List<WrapCard> get cards {
    final b = business;
    if (b != null) {
      return [
        WrapCard.intro,
        if (now.quizInMonths != null) WrapCard.quiz,
        if (b.revenueMinor != 0 || b.costsMinor != 0) WrapCard.profit,
        if (b.hasCash) WrapCard.cashFlow,
        if (b.hasWork) WrapCard.work,
        if (b.timing.issued > 0) WrapCard.invoices,
        if (now.financialCostsMinor > 0) WrapCard.costs,
        WrapCard.share,
      ];
    }
    return [
      WrapCard.intro,
      if (now.quizMonths != null) WrapCard.quiz,
      if (now.moneyInMinor > 0 || now.borrowedMinor > 0) WrapCard.moneyIn,
      if (now.moneyInMinor > 0 || now.moneyOutMinor > 0) WrapCard.cashFlow,
      if (now.hasPersonality) WrapCard.moneyType,
      if (now.places.isNotEmpty) WrapCard.places,
      if (now.people.isNotEmpty) WrapCard.person,
      if (now.topWeekday != null) WrapCard.rhythm,
      if (now.financialCostsMinor > 0) WrapCard.costs,
      if (now.fulizaDraws > 0 || now.noRecordedSpendDays > 0) WrapCard.habits,
      if (businesses.isNotEmpty) WrapCard.businesses,
      WrapCard.share,
    ];
  }

  /// Money received against the year before, in whole percent.
  int? get inChangePercent =>
      percentChange(before?.moneyInMinor, now.moneyInMinor);

  /// Financial costs against the year before, in whole percent.
  int? get costsChangePercent =>
      percentChange(before?.financialCostsMinor, now.financialCostsMinor);
}
