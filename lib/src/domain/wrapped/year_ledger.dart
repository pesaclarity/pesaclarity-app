import '../books/business_report.dart';
import '../ledger/ledger_entry.dart';
import '../ledger/ledger_queries.dart';
import '../ledger/ledger_role.dart';
import '../ledger/ledger_totals.dart';
import '../time/calendar.dart';

/// What the records of one space cover over a stretch `[from, to)`: when
/// they start, and the months inside the stretch with no record at all.
/// A day the records do not cover is never read as a day without spending,
/// and a stretch they do not fully cover is never compared with another.
class YearCoverage {
  const YearCoverage({
    required this.from,
    required this.to,
    required this.firstRecord,
    required this.monthsWithRecords,
    required this.emptyMonths,
  });

  /// [records] are the dates of every record the space holds, in any
  /// currency and on any day.
  factory YearCoverage.of(
    Iterable<CalendarDate> records, {
    required CalendarDate from,
    required CalendarDate to,
  }) {
    CalendarDate? first;
    final months = <YearMonth>{};
    for (final d in records) {
      if (first == null || d.isBefore(first)) first = d;
      if (!d.isBefore(from) && d.isBefore(to)) months.add(d.yearMonth);
    }
    final empty = <YearMonth>[];
    if (first != null) {
      final last = to.addDays(-1);
      for (
        var m = from.yearMonth;
        !m.firstDay.isAfter(last);
        m = YearMonth(m.year, m.month + 1)
      ) {
        // Months before the records begin are not covered, not empty.
        if (m.lastDay.isBefore(first)) continue;
        if (!months.contains(m)) empty.add(m);
      }
    }
    return YearCoverage(
      from: from,
      to: to,
      firstRecord: first,
      monthsWithRecords: months.length,
      emptyMonths: empty,
    );
  }

  final CalendarDate from;
  final CalendarDate to;

  /// The space's first record ever; null with none.
  final CalendarDate? firstRecord;

  /// Months of the stretch with at least one record.
  final int monthsWithRecords;

  /// Months of the stretch, on or after the records begin, with no record:
  /// most likely history that was never read in, not a month of nothing.
  final List<YearMonth> emptyMonths;

  /// The first day the records cover: [from], or the first record when it
  /// comes later; null when there are no records.
  CalendarDate? get start => switch (firstRecord) {
    null => null,
    final f when f.isAfter(from) => f,
    _ => from,
  };

  /// Whether records reach back to the stretch's start, give or take
  /// [startSlackDays], and no month in it is empty: only such a stretch is
  /// compared with another. A first record a few days in is a quiet start
  /// to the year; one weeks in is history the app never read.
  bool get complete =>
      firstRecord != null &&
      !firstRecord!.isAfter(from.addDays(startSlackDays)) &&
      emptyMonths.isEmpty;

  /// How many days after a stretch starts its records may begin, for the
  /// stretch to count as covered from its start ([complete]).
  static const startSlackDays = 7;

  /// Whether [day] is a day the records cover: inside the stretch, on or
  /// after the first record and not in an empty month.
  bool covers(CalendarDate day) {
    final s = start;
    if (s == null || day.isBefore(s) || !day.isBefore(to)) return false;
    return !emptyMonths.contains(day.yearMonth);
  }

  /// Days of the stretch the records cover.
  int get coveredDays {
    var n = 0;
    for (var d = start ?? to; d.isBefore(to); d = d.addDays(1)) {
      if (covers(d)) n++;
    }
    return n;
  }

  /// Days in the stretch.
  int get days => from.daysUntil(to);
}

/// One stretch's figures as the shared query layer reads them
/// ([LedgerQueries]): the same totals Home, Activity, Insights, Health and
/// the reports show for the same space, currency and days, so Your year
/// never counts money by rules of its own. Records in another currency
/// with no rate are listed in [unconverted], never added in.
class YearLedger {
  const YearLedger({
    required this.currency,
    required this.totals,
    required this.months,
    required this.dailyOutMinor,
    required this.fulizaChargesMinor,
    required this.exchangeMinor,
    required this.interestMinor,
    required this.unconverted,
    this.incomplete = const {},
    this.profitAndLoss,
    this.cashTotals,
    this.receivablesMinor = 0,
    this.stockMinor = 0,
    this.suppliersPaidMinor = 0,
    this.ownerInMinor = 0,
    this.ownerOutMinor = 0,
  });

  /// Reads `[from, to)` of [spaceId] from [queries]. [history] is the
  /// space's records as the journal reads them (whole, not split), reaching
  /// back before [from]. With [business], the books' profit and loss, the
  /// cash figures, what customers owe and stock at the end, what was paid
  /// to suppliers and the owner's money in and out are read too.
  factory YearLedger.read(
    LedgerQueries queries,
    Iterable<LedgerEntry> history, {
    required String spaceId,
    required CalendarDate from,
    required CalendarDate to,
    String? currency,
    bool business = false,
  }) {
    final last = to.addDays(-1);
    FinancialScope scope(
      CalendarDate a,
      CalendarDate b, {
      AccountScope accounts = AccountScope.all,
      Basis basis = Basis.accrual,
    }) => FinancialScope.days(
      spaceId,
      a,
      b,
      currency: currency,
      accounts: accounts,
      basis: basis,
    );
    final year = scope(from, last);
    final figure = queries.totals(year);
    final owner = business ? queries.ownerMoney(year).value : null;
    final code = year.currency;
    final months = <YearMonth, LedgerTotals>{};
    for (
      var m = from.yearMonth;
      !m.firstDay.isAfter(last);
      m = YearMonth(m.year, m.month + 1)
    ) {
      final a = m.firstDay.isBefore(from) ? from : m.firstDay;
      final b = m.lastDay.isAfter(last) ? last : m.lastDay;
      months[m] = queries.totals(scope(a, b)).value;
    }
    final inStretch = [
      for (final e in history)
        if (!e.date.isBefore(from) && e.date.isBefore(to)) e,
    ];
    // Each day's money out as Home's day lines count it.
    final days = queries.byDay(
      scope(from, last, accounts: AccountScope.everyAccount),
      [
        for (final e in inStretch)
          if (!e.isOffAccount && !e.isOutsidePayment) e,
      ],
    );
    final journal = queries.journal;
    var fuliza = journal.fulizaChargesApartIn(
      currency: code,
      from: from.startInstant,
      to: to.startInstant,
    );
    var exchange = 0, interest = 0;
    final unconverted = <String, int>{};
    for (final e in inStretch) {
      if (e.currency != code) {
        if (!cancelsOut(e)) {
          unconverted[e.currency] = (unconverted[e.currency] ?? 0) + 1;
        }
        continue;
      }
      fuliza +=
          journal
              .partsIn(e, from: from.startInstant, to: to.startInstant)
              ?.fulizaChargesMinor ??
          0;
      exchange += e.exchangeCostMinor ?? 0;
      interest += interestOf(e);
    }
    return YearLedger(
      currency: code,
      totals: figure.value,
      months: months,
      dailyOutMinor: {
        for (final MapEntry(:key, :value) in days.entries)
          key: value.spendingMinor + value.feesMinor,
      },
      fulizaChargesMinor: fuliza,
      exchangeMinor: exchange,
      interestMinor: interest,
      unconverted: unconverted,
      incomplete: figure.incomplete.toSet(),
      profitAndLoss: business ? queries.profitAndLossOf(year).value : null,
      cashTotals: business
          ? queries.totals(scope(from, last, basis: Basis.cash)).value
          : null,
      receivablesMinor: business ? queries.receivables(year).value : 0,
      stockMinor: business ? queries.stockValue(year).value : 0,
      suppliersPaidMinor: business ? queries.paidToSuppliers(year).value : 0,
      ownerInMinor: owner?.inMinor ?? 0,
      ownerOutMinor: owner?.outMinor ?? 0,
    );
  }

  /// The currency every figure is in.
  final String currency;

  /// The stretch's totals ([LedgerQueries.totals]).
  final LedgerTotals totals;

  /// Each month's totals, for the part of it inside the stretch.
  final Map<YearMonth, LedgerTotals> months;

  /// Each day's money out (spending and charges) as Home's day lines
  /// count it; a day with no record is not in it. Daily Fuliza charges
  /// belong to no day.
  final Map<CalendarDate, int> dailyOutMinor;

  /// What Fuliza charged: access fees and daily charges, as the journal
  /// posts them. Part of [LedgerTotals.feesMinor].
  final int fulizaChargesMinor;

  /// What exchanging between currencies cost (below zero for a gain). Part
  /// of [LedgerTotals.feesMinor].
  final int exchangeMinor;

  /// Interest paid on loans other than Fuliza: spending, filed under Loan
  /// interest ([interestOf]).
  final int interestMinor;

  /// Records in another currency with no rate to convert them, by
  /// currency: how many there were. They are in no figure.
  final Map<String, int> unconverted;

  /// Why the figures may not be the whole story ([LedgerFigure.incomplete]).
  final Set<Incomplete> incomplete;

  /// The books' profit and loss over the stretch; business spaces only.
  final ProfitAndLoss? profitAndLoss;

  /// The stretch's totals on a cash basis; business spaces only.
  final LedgerTotals? cashTotals;

  /// What customers owed at the end of the stretch; business spaces only.
  final int receivablesMinor;

  /// Stock on the books at the end of the stretch; business spaces only.
  final int stockMinor;

  /// Cash paid to suppliers for what was bought on credit
  /// ([LedgerQueries.paidToSuppliers]); business spaces only.
  final int suppliersPaidMinor;

  /// The owner's own money put in (Put money in) and taken out (Paid
  /// yourself) over the stretch ([LedgerQueries.ownerMoney]); business
  /// spaces only. Neither is revenue, a cost, cash in or cash out.
  final int ownerInMinor;
  final int ownerOutMinor;

  /// Money out: spending and charges, as Home counts it.
  int get moneyOutMinor => totals.spendingMinor + totals.feesMinor;

  /// Charges other than Fuliza's and exchange: transaction costs and bank
  /// charges. The three parts add up to [LedgerTotals.feesMinor].
  int get chargesMinor => totals.feesMinor - fulizaChargesMinor - exchangeMinor;

  /// Financial costs: every fee and charge, and loan interest.
  int get financialCostsMinor => totals.feesMinor + interestMinor;
}
