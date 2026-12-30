import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/hours/hours.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/domain/wrapped/money_type.dart';
import 'package:pesaclarity/src/domain/wrapped/year_ledger.dart';
import 'package:pesaclarity/src/domain/wrapped/year_review.dart';

import '../../helpers/wrap_ledger.dart';

var _id = 0;

LedgerEntry _e(
  CalendarDate day,
  int shillings, {
  TransactionKind kind = TransactionKind.till,
  bool inflow = false,
  String? payee,
  int? categoryId,
  CategoryType? type = CategoryType.expense,
  LeakType leak = LeakType.none,
  int fee = 0,
}) => LedgerEntry(
  id: ++_id,
  accountId: 1,
  occurredAt: day.startInstant.add(const Duration(hours: 10)),
  amountMinor: shillings * 100,
  direction: inflow
      ? TransactionDirection.inflow
      : TransactionDirection.outflow,
  kind: kind,
  payeeName: payee,
  payeeId: payee?.hashCode,
  categoryId: categoryId,
  categoryType: type,
  leakType: leak,
  feeMinor: fee * 100,
);

/// A synthetic year: pay on the 1st, groceries weekly, rent by paybill,
/// money home to Mum, a December spike.
List<LedgerEntry> _year(int year, {int pay = 100000, int mum = 8000}) => [
  for (var m = 1; m <= 12; m++) ...[
    _e(
      CalendarDate(year, m, 1),
      pay,
      inflow: true,
      kind: TransactionKind.received,
      payee: 'Employer',
      type: CategoryType.income,
    ),
    _e(
      CalendarDate(year, m, 2),
      30000,
      kind: TransactionKind.paybill,
      payee: 'Rent paybill',
      categoryId: 2,
    ),
    _e(
      CalendarDate(year, m, 5),
      mum,
      kind: TransactionKind.sent,
      payee: 'Mum',
      leak: LeakType.family,
      fee: 100,
    ),
    for (final d in [6, 13, 20, 27])
      _e(CalendarDate(year, m, d), 4000, payee: 'Naivas', categoryId: 1),
    if (m == 12)
      _e(CalendarDate(year, m, 15), 40000, payee: 'Naivas', categoryId: 1),
  ],
];

void main() {
  const keys = {1: 'groceries', 2: 'rent'};

  test('a year against the one before', () {
    final review = wrapReview(
      [..._year(2025, pay: 80000), ..._year(2026)],
      year: 2026,
      today: CalendarDate(2026, 12, 31),
      categoryKeys: keys,
      name: 'Amani',
    );
    final now = review.now;
    expect(review.before, isNotNull);
    expect(review.soFar, isFalse);
    expect(now.topMonth, 12);
    expect(now.quizMonths, contains(12));
    expect(now.quizMonths, hasLength(3));
    expect(now.places.first.name, 'Rent paybill');
    expect(now.places[1].generic, 'a supermarket');
    expect(now.people.single.generic, 'a family member');
    expect(now.people.single.count, 12);
    // Mum's 100 fee each month: 12 x 100 = 1,200.
    expect(now.ledger.chargesMinor, 12 * 10000);
    expect(now.financialCostsMinor, 12 * 10000);
    // Money received 12 x 100,000 against 12 x 80,000: up 25%.
    expect(review.inChangePercent, 25);
    // Pay from one employer on the 1st of each month: a steady payday.
    expect(now.payday?.count, 12);
    expect(now.daysLasted, isNotNull);
    expect(review.cards, containsAll([WrapCard.quiz, WrapCard.costs]));
    expect(review.cards, isNot(contains(WrapCard.businesses)));
  });

  test('any past year compares with the year before it', () {
    final review = wrapReview(
      [..._year(2024), ..._year(2025), ..._year(2026)],
      year: 2025,
      today: CalendarDate(2026, 6, 1),
      categoryKeys: keys,
    );
    expect(review.year, 2025);
    expect(review.now.to, CalendarDate(2026, 1, 1));
    expect(review.before!.from, CalendarDate(2024, 1, 1));
    expect(review.before!.to, CalendarDate(2025, 1, 1));
    expect(review.inChangePercent, 0);
  });

  test('a first year has no comparisons, a year still going is "so far"', () {
    final review = wrapReview(
      _year(2026).where((e) => e.date.month >= 11).toList(),
      year: 2026,
      today: CalendarDate(2026, 12, 5),
    );
    expect(review.before, isNull);
    expect(review.beforeUncovered, isFalse);
    expect(review.soFar, isTrue);
    expect(review.cards, isNot(contains(WrapCard.quiz)));
    // Records start on 1 November: the days before are not covered.
    expect(review.now.coverage.start, CalendarDate(2026, 11, 1));
    expect(review.now.coverage.complete, isFalse);
  });

  test('a year that is over is not "so far"', () {
    final review = wrapReview(
      _year(2025),
      year: 2025,
      today: CalendarDate(2026, 3, 1),
    );
    expect(review.soFar, isFalse);
    expect(review.now.to, CalendarDate(2026, 1, 1));
  });

  test('when it shows and opens by itself', () {
    expect(wrapYearOn(CalendarDate(2026, 12, 1)), 2026);
    expect(wrapYearOn(CalendarDate(2027, 1, 31)), 2026);
    expect(wrapYearOn(CalendarDate(2026, 11, 30)), isNull);
    bool opens(CalendarDate d, Set<int> seen) =>
        wrapOpensItself(d, seenYears: seen, hasTransactions: true);
    expect(opens(CalendarDate(2026, 12, 3), {}), isTrue);
    expect(opens(CalendarDate(2026, 12, 3), {2026}), isFalse);
    expect(opens(CalendarDate(2026, 11, 3), {}), isFalse);
    expect(opens(CalendarDate(2027, 1, 3), {}), isFalse);
    expect(
      wrapOpensItself(
        CalendarDate(2026, 12, 3),
        seenYears: {},
        hasTransactions: false,
      ),
      isFalse,
    );
  });

  test('invoice payment timing, as known at the end of the year', () {
    // Five invoices in 2026, read on 6 December (the stretch ends then):
    // - due 5 Apr, paid 1 Apr: on time (27 days from issue);
    // - due 5 Jun, paid 1 Jul: late (57 days);
    // - due 1 Nov, unpaid: overdue;
    // - due 20 Dec, unpaid: not yet due;
    // - no due date, paid 10 Oct: neither on time nor late (9 days).
    // One from 2025 is not this year's.
    final t = InvoiceTiming.of(
      [
        _invoice(
          CalendarDate(2026, 3, 5),
          CalendarDate(2026, 4, 5),
          10000,
          paid: CalendarDate(2026, 4, 1),
        ),
        _invoice(
          CalendarDate(2026, 5, 5),
          CalendarDate(2026, 6, 5),
          5000,
          paid: CalendarDate(2026, 7, 1),
        ),
        _invoice(CalendarDate(2026, 10, 1), CalendarDate(2026, 11, 1), 2000),
        _invoice(CalendarDate(2026, 11, 20), CalendarDate(2026, 12, 20), 3000),
        _invoice(
          CalendarDate(2026, 10, 1),
          null,
          700,
          paid: CalendarDate(2026, 10, 10),
          currency: 'USD',
        ),
        _invoice(
          CalendarDate(2025, 12, 1),
          CalendarDate(2026, 1, 1),
          999,
          paid: CalendarDate(2026, 2, 1),
        ),
      ],
      from: CalendarDate(2026, 1, 1),
      to: CalendarDate(2026, 12, 6),
    );
    expect(t.issued, 5);
    expect(t.paidOnTime, 1);
    expect(t.paidLate, 1);
    expect(t.overdue, 1);
    expect(t.notYetDue, 1);
    expect(t.noDueDate, 1);
    // Only invoices due by the end count in "on time": 1 of 3.
    expect(t.due, 3);
    // (27 + 57 + 9) / 3 = 31.
    expect(t.averageDaysToPay, 31);
    // Each currency apart: 10,000 + 5,000 + 2,000 + 3,000 KES; 700 USD.
    expect(t.invoiced, {'KES': 2000000, 'USD': 70000});
  });

  test('a payment after the year ends is not paid in the year', () {
    final t = InvoiceTiming.of(
      [
        _invoice(
          CalendarDate(2025, 11, 1),
          CalendarDate(2025, 12, 1),
          100,
          paid: CalendarDate(2026, 1, 15),
        ),
      ],
      from: CalendarDate(2025, 1, 1),
      to: CalendarDate(2026, 1, 1),
    );
    expect(t.overdue, 1);
    expect(t.paidLate, 0);
    expect(t.averageDaysToPay, isNull);
  });

  test('a business year from its books', () {
    // A consultant: 90,000 from a client each month (income), desk rent
    // 15,000 with a 50 fee each month. To 31 December: revenue
    // 12 x 90,000 = 1,080,000; costs 12 x 15,050 = 180,600; profit
    // 899,400. Cash in and out are the same here, nothing on credit.
    final entries = [
      for (var m = 1; m <= 12; m++) ...[
        _e(
          CalendarDate(2026, m, 3),
          90000,
          inflow: true,
          kind: TransactionKind.received,
          payee: 'Sample Client',
          type: CategoryType.income,
        ),
        _e(
          CalendarDate(2026, m, 6),
          15000,
          kind: TransactionKind.paybill,
          payee: 'Desk rent',
          fee: 50,
        ),
      ],
    ];
    final review = wrapReview(
      entries,
      year: 2026,
      today: CalendarDate(2027, 1, 10),
      space: wrapStudio,
      hours: [
        for (var d = 1; d <= 3; d++)
          HourEntry(
            id: d,
            client: 'Acme',
            project: 'Backend',
            what: 'Build',
            day: CalendarDate(2026, 3, d),
            minutes: 480,
          ),
      ],
    );
    final b = review.business!;
    expect(b.revenueMinor, 1080000 * 100);
    expect(b.costsMinor, 180600 * 100);
    expect(b.profitMinor, 899400 * 100);
    expect(b.cashInMinor, 1080000 * 100);
    expect(b.cashOutMinor, 180600 * 100);
    expect(b.daysWorked, 3);
    expect(b.minutes, 1440);
    expect(b.busiestProject, 'Backend');
    expect(b.customers, 1);
    // No year before: nothing to compare.
    expect(b.profitChangePercent, isNull);
    expect(review.cards, [
      WrapCard.intro,
      WrapCard.quiz,
      WrapCard.profit,
      WrapCard.cashFlow,
      WrapCard.work,
      WrapCard.costs,
      WrapCard.share,
    ]);
  });

  test('everyday equivalents', () {
    expect(everydayOf(2400000), (
      count: 8,
      what: 'months of home internet at KES 3,000',
    ));
    expect(everydayOf(60000), (count: 4, what: 'plates of chips at KES 150'));
  });

  test('coverage: empty months and late starts are not covered days', () {
    // Records on 10 Feb and 10 Apr 2026 only: January is before they
    // start, March is empty.
    final c = YearCoverage.of(
      [CalendarDate(2026, 2, 10), CalendarDate(2026, 4, 10)],
      from: CalendarDate(2026, 1, 1),
      to: CalendarDate(2026, 5, 1),
    );
    expect(c.start, CalendarDate(2026, 2, 10));
    expect(c.emptyMonths, [YearMonth(2026, 3)]);
    expect(c.complete, isFalse);
    expect(c.covers(CalendarDate(2026, 1, 20)), isFalse);
    expect(c.covers(CalendarDate(2026, 3, 15)), isFalse);
    expect(c.covers(CalendarDate(2026, 2, 15)), isTrue);
    // 10 Feb to 28 Feb (19 days) and April (30 days).
    expect(c.coveredDays, 19 + 30);
  });

  group('money types', () {
    MoneyPattern p({
      double family = 0,
      double bills = 0,
      double saved = 0,
      double weekend = 0,
      double cash = 0,
      double business = 0,
      double? spread,
    }) => (
      familyShare: family,
      billShare: bills,
      savedShare: saved,
      weekendShare: weekend,
      cashShare: cash,
      businessShare: business,
      monthlySpread: spread,
    );

    test('each rule picks its type', () {
      expect(pickMoneyType(p(family: 0.4)).type, MoneyType.provider);
      expect(pickMoneyType(p(bills: 0.6)).type, MoneyType.billPayer);
      expect(pickMoneyType(p(saved: 0.3)).type, MoneyType.steadySaver);
      expect(pickMoneyType(p(weekend: 0.5)).type, MoneyType.weekendSpender);
      expect(pickMoneyType(p(cash: 0.5)).type, MoneyType.cashMover);
      expect(pickMoneyType(p(business: 0.6)).type, MoneyType.hustler);
      expect(pickMoneyType(p(spread: 0.05)).type, MoneyType.planner);
      expect(pickMoneyType(p()).type, MoneyType.balancer);
    });

    test('near miss is the runner-up within reach', () {
      final pick = pickMoneyType(p(family: 0.4, saved: 0.18));
      expect(pick.type, MoneyType.provider);
      expect(pick.nearMiss, MoneyType.steadySaver);
      expect(pickMoneyType(p(family: 0.4)).nearMiss, isNull);
      expect(pickMoneyType(p(cash: 0.2)).nearMiss, MoneyType.cashMover);
    });

    test('a year with money home is The Provider', () {
      final review = wrapReview(
        _year(2026, mum: 40000),
        year: 2026,
        today: CalendarDate(2026, 12, 31),
      );
      expect(review.now.moneyType.type, MoneyType.provider);
    });
  });
}

WrapInvoice _invoice(
  CalendarDate issued,
  CalendarDate? due,
  int shillings, {
  CalendarDate? paid,
  String currency = 'KES',
}) => (
  issuedOn: issued,
  dueOn: due,
  amountMinor: shillings * 100,
  currency: currency,
  client: 'Sample Client',
  paidOn: paid,
);
