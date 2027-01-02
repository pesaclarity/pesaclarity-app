// Your year's financial integrity (owner's brief, 30 Dec 2026): missing
// exchange rates, borrowing and Fuliza, savings and investments,
// incomplete histories, equivalent periods and sharing privacy. Every
// expected figure is worked out by hand in the comments, from the records
// each test makes. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/financial_scope.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/domain/wrapped/year_review.dart';
import 'package:pesaclarity/src/features/wrapped/presentation/wrapped_cards.dart';

import '../../helpers/fuliza_audit.dart' as fa;
import '../../helpers/wrap_ledger.dart';
import '../../helpers/year_review_sample.dart';

var _id = 0;

LedgerEntry _e(
  CalendarDate day,
  int amount, {
  bool inflow = false,
  TransactionKind? kind,
  CategoryType? type,
  String? payee,
  String currency = 'KES',
}) => LedgerEntry(
  id: ++_id,
  accountId: 1,
  occurredAt: day.startInstant.add(const Duration(hours: 10)),
  amountMinor: amount * 100,
  direction: inflow
      ? TransactionDirection.inflow
      : TransactionDirection.outflow,
  kind: kind ?? (inflow ? TransactionKind.received : TransactionKind.paybill),
  payeeName: payee,
  payeeId: payee?.hashCode,
  categoryType: type,
  currency: currency,
);

final _jan1 = CalendarDate(2026, 1, 1);
final _nextJan1 = CalendarDate(2027, 1, 1);

void main() {
  test('a currency with no exchange rate is in no total, and said so', () {
    // 50,000 KES salary and 2,000 KES at Naivas; USD 200 in and USD 30 out
    // with no rate to KES. Money received 50,000 and money out 2,000: the
    // dollars are never added in as if they were shillings (the old year
    // read 50,200 in and 2,030 out).
    final history = [
      _e(
        CalendarDate(2026, 3, 1),
        50000,
        inflow: true,
        type: CategoryType.income,
      ),
      _e(
        CalendarDate(2026, 3, 5),
        200,
        inflow: true,
        type: CategoryType.income,
        currency: 'USD',
      ),
      _e(
        CalendarDate(2026, 3, 6),
        30,
        kind: TransactionKind.paybill,
        type: CategoryType.expense,
        payee: 'Sample SaaS',
        currency: 'USD',
      ),
      _e(
        CalendarDate(2026, 3, 7),
        2000,
        kind: TransactionKind.till,
        type: CategoryType.expense,
        payee: 'Naivas',
      ),
    ];
    final f = wrapFigures(history, from: _jan1, to: _nextJan1);
    expect(f.currency, 'KES');
    expect(f.moneyInMinor, 50000 * 100);
    expect(f.moneyOutMinor, 2000 * 100);
    expect(f.ledger.unconverted, {'USD': 2});
    expect(f.ledger.incomplete, contains(Incomplete.unconvertedCurrency));
    expect(f.places.map((p) => p.name), ['Naivas']);
    // Still four transactions in the year.
    expect(f.transactions, 4);

    final review = wrapReview(
      history,
      year: 2026,
      today: CalendarDate(2026, 12, 30),
    );
    expect(
      coverageNotes(review),
      contains(
        '2 transactions in USD are in no total: there is no exchange '
        'rate.',
      ),
    );
  });

  test('Fuliza: borrowing and principal repaid are neither in nor out', () {
    // The Fuliza audit's events, still owing: a 1,000 payment from an
    // empty wallet (Fuliza draws 1,000, fee 10); 3,000 arrives and M-Pesa
    // keeps 1,010 for Fuliza; a 2,490 payment (Fuliza draws 500, fee 5).
    final events = [
      fa.msg(1, fa.eat(2026, 10, 10, 9), fa.kes(1000), balance: 0),
      fa.draw(
        2,
        fa.eat(2026, 10, 10, 9, 0, 20),
        fa.kes(1000),
        fa.kes(10),
        owed: fa.kes(1010),
      ),
      fa.msg(
        3,
        fa.eat(2026, 10, 12, 8),
        fa.kes(3000),
        into: true,
        kind: TransactionKind.received,
        categoryType: CategoryType.income,
        balance: fa.kes(1990),
      ),
      fa.msg(4, fa.eat(2026, 10, 15, 9), fa.kes(2490), balance: 0),
      fa.draw(
        5,
        fa.eat(2026, 10, 15, 9, 0, 20),
        fa.kes(500),
        fa.kes(5),
        owed: fa.kes(505),
      ),
    ];
    final f = wrapFigures(
      events,
      from: _jan1,
      to: _nextJan1,
      accounts: [fa.mpesa],
    );
    // Money received: the 3,000 income alone. The 1,500 Fuliza lent is
    // borrowed, never money received (the old year counted 4,500 in).
    expect(f.moneyInMinor, fa.kes(3000));
    expect(f.borrowedMinor, fa.kes(1500));
    // Money out: 1,000 + 2,490 spent and the 10 + 5 access fees, 3,505.
    // The 1,000 principal M-Pesa kept back is debt repaid, not money out.
    expect(f.moneyOutMinor, fa.kes(3505));
    expect(f.debtRepaidMinor, fa.kes(1000));
    // The access fees are financial costs, and Fuliza charges.
    expect(f.financialCostsMinor, fa.kes(15));
    expect(f.ledger.fulizaChargesMinor, fa.kes(15));
    expect(f.fulizaDraws, 2);
    // Net cash flow: 3,000 - 3,505 = -505.
    expect(f.netCashFlowMinor, -fa.kes(505));
  });

  test('savings and investments: saved, not spent; returns are income', () {
    // Salary 60,000. 10,000 into M-Shwari, 4,000 back out of it, 20,000
    // into a money market fund, which pays 1,500 in returns (filed as
    // income). 5,000 on groceries.
    final history = [
      _e(
        CalendarDate(2026, 1, 25),
        60000,
        inflow: true,
        type: CategoryType.income,
        payee: 'Employer',
      ),
      _e(
        CalendarDate(2026, 1, 26),
        10000,
        type: CategoryType.savings,
        payee: 'M-Shwari',
      ),
      _e(
        CalendarDate(2026, 2, 10),
        4000,
        inflow: true,
        type: CategoryType.savings,
        payee: 'M-Shwari',
      ),
      _e(
        CalendarDate(2026, 3, 1),
        20000,
        type: CategoryType.savings,
        payee: 'Sample MMF',
      ),
      _e(
        CalendarDate(2026, 3, 3),
        5000,
        kind: TransactionKind.till,
        type: CategoryType.expense,
        payee: 'Naivas',
      ),
      _e(
        CalendarDate(2026, 6, 30),
        1500,
        inflow: true,
        type: CategoryType.income,
        payee: 'Sample MMF',
      ),
    ];
    final f = wrapFigures(history, from: _jan1, to: _nextJan1);
    // Income: 60,000 + 1,500 = 61,500. Money back from savings is not.
    expect(f.incomeMinor, 61500 * 100);
    expect(f.moneyInMinor, 61500 * 100);
    // Saved: 10,000 - 4,000 + 20,000 = 26,000.
    expect(f.savedMinor, 26000 * 100);
    // Money out: groceries alone, 5,000.
    expect(f.moneyOutMinor, 5000 * 100);
    // Net cash flow 61,500 - 5,000 = 56,500, apart from the savings rate:
    // 26,000 / 61,500 = 42.3%, so 42%.
    expect(f.netCashFlowMinor, 56500 * 100);
    expect(f.savingsRatePercent, 42);
    // Savings are no "place" money went.
    expect(f.places.map((p) => p.name), ['Naivas']);
  });

  test('missing history is never a no-spend day', () {
    // Records start on Tuesday 10 March 2026: spending on each weekday to
    // 31 March. 10 to 31 March is 22 days, 6 of them weekend days (14, 15,
    // 21, 22, 28, 29). The 68 days before the records are not counted:
    // the old year said 74 no-spend days.
    final history = [
      _e(
        CalendarDate(2026, 3, 10),
        30000,
        inflow: true,
        type: CategoryType.income,
      ),
      for (
        var d = CalendarDate(2026, 3, 10);
        d.isBefore(CalendarDate(2026, 4, 1));
        d = d.addDays(1)
      )
        if (d.weekday <= 5)
          _e(d, 500, kind: TransactionKind.till, type: CategoryType.expense),
    ];
    final f = wrapFigures(history, from: _jan1, to: CalendarDate(2026, 4, 1));
    expect(f.coverage.start, CalendarDate(2026, 3, 10));
    expect(f.coverage.coveredDays, 22);
    expect(f.coverage.complete, isFalse);
    expect(f.noRecordedSpendDays, 6);
    expect(f.longestRun, 2);

    final review = wrapReview(
      history,
      year: 2026,
      today: CalendarDate(2026, 3, 31),
    );
    expect(coverageNotes(review), contains('Your records start on 10 March.'));
    expect(
      habitsCard(review).summary,
      contains('days with no recorded spending'),
    );
  });

  test('a year before with partial records is not compared', () {
    // 2025 has records from September only; 2026 from January. Comparing
    // money received with 2025's four months would read as a rise.
    final history = [
      for (var m = 9; m <= 12; m++)
        _e(
          CalendarDate(2025, m, 1),
          40000,
          inflow: true,
          type: CategoryType.income,
        ),
      for (var m = 1; m <= 12; m++) ...[
        _e(
          CalendarDate(2026, m, 1),
          40000,
          inflow: true,
          type: CategoryType.income,
        ),
        _e(
          CalendarDate(2026, m, 3),
          5000,
          kind: TransactionKind.till,
          type: CategoryType.expense,
        ),
      ],
    ];
    final review = wrapReview(
      history,
      year: 2026,
      today: CalendarDate(2027, 1, 5),
    );
    expect(review.before, isNull);
    expect(review.beforeUncovered, isTrue);
    expect(review.inChangePercent, isNull);
    expect(
      coverageNotes(review),
      // HX-62: the note gives the dates each stretch covers.
      contains(
        'Covers 1 Jan to 31 Dec. 2025 covers 1 Sep to 31 Dec, so the two '
        'are not compared.',
      ),
    );
  });

  test('a year so far is compared with the same days the year before', () {
    // Pay on the 1st of each month, 100,000 in 2025 and 110,000 in 2026,
    // 20,000 spent on the 2nd, and a 500,000 bonus on 20 Dec 2025. On
    // 10 June 2026: 1 Jan to 10 Jun, six pays each year. Money received
    // 660,000 against 600,000: up 10%. (Against the whole of 2025,
    // 1,700,000, it would read as down 61%.)
    final history = [
      for (final (year, pay) in [(2025, 100000), (2026, 110000)])
        for (var m = 1; m <= (year == 2025 ? 12 : 6); m++) ...[
          _e(
            CalendarDate(year, m, 1),
            pay,
            inflow: true,
            type: CategoryType.income,
          ),
          _e(
            CalendarDate(year, m, 2),
            20000,
            kind: TransactionKind.till,
            type: CategoryType.expense,
          ),
        ],
      _e(
        CalendarDate(2025, 12, 20),
        500000,
        inflow: true,
        type: CategoryType.income,
      ),
    ];
    final review = wrapReview(
      history,
      year: 2026,
      today: CalendarDate(2026, 6, 10),
    );
    expect(review.soFar, isTrue);
    expect(review.now.to, CalendarDate(2026, 6, 11));
    expect(review.before!.from, CalendarDate(2025, 1, 1));
    expect(review.before!.to, CalendarDate(2025, 6, 11));
    expect(review.now.moneyInMinor, 660000 * 100);
    expect(review.before!.moneyInMinor, 600000 * 100);
    expect(review.inChangePercent, 10);
  });

  test('29 February is compared with the same days of a common year', () {
    // 2028 is a leap year. On 29 Feb 2028 the year so far is 1 Jan to
    // 29 Feb (60 days); the year before, 1 Jan to 28 Feb 2027 (59 days,
    // all of January and February): its end, 1 March, is a year before
    // 1 March 2028.
    expect(yearBefore(CalendarDate(2028, 2, 29)), CalendarDate(2027, 3, 1));
    expect(yearBefore(CalendarDate(2028, 3, 1)), CalendarDate(2027, 3, 1));
    final history = [
      for (final y in [2027, 2028])
        for (var m = 1; m <= 2; m++)
          _e(
            CalendarDate(y, m, 1),
            1000,
            inflow: true,
            type: CategoryType.income,
          ),
    ];
    final review = wrapReview(
      history,
      year: 2028,
      today: CalendarDate(2028, 2, 29),
    );
    expect(review.now.to, CalendarDate(2028, 3, 1));
    expect(review.before!.to, CalendarDate(2027, 3, 1));
    expect(review.inChangePercent, 0);
  });

  group('sharing privacy', () {
    final personal = sampleYearReview(businesses: [sampleBusinessLine]);
    final business = sampleBusinessReview();
    final digit = RegExp(r'\d');

    test('hidden by default: no name, amount or rate', () {
      final rows = shareRows(personal, hidden: true);
      final values = rows.map((r) => r.$2).join(' | ');
      for (final p in [...personal.now.places, ...personal.now.people]) {
        expect(values, isNot(contains(p.name)));
      }
      for (final (label, value) in rows) {
        if (label == 'Pay lasted') continue; // days, not money
        expect(value, isNot(contains(digit)), reason: label);
      }
    });

    test('a business hides its amounts, counts and clients', () {
      final rows = shareRows(business, hidden: true);
      for (final (label, value) in rows) {
        expect(value, isNot(contains(digit)), reason: label);
        expect(value, isNot(contains('Sample Client')));
        expect(value, isNot(contains('Sample Agency')));
      }
      expect(rows.map((r) => r.$1), containsAll(['Revenue', 'Profit']));
    });

    test('shown only when the person turns hiding off', () {
      final rows = Map.fromEntries(
        shareRows(personal, hidden: false).map((r) => MapEntry(r.$1, r.$2)),
      );
      expect(rows['Top spot'], personal.now.places.first.name);
      expect(rows['Money received'], 'KES 1,440,000');
    });
  });
}
