import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/domain/wrapped/money_type.dart';
import 'package:pesaclarity/src/domain/wrapped/year_compare.dart';

import '../../helpers/year_review_sample.dart';

/// Every month from day [first] to day [last] of [year], as a months field.
int _monthsOf(int year, int first, int last) {
  final jan1 = CalendarDate(year, 1, 1);
  var months = 0;
  for (var i = first; i <= last; i++) {
    months |= 1 << (jan1.addDays(i - 1).month - 1);
  }
  return months;
}

/// A dated card for 2026 from day [first] to day [last], every month in
/// between covered unless [months] says otherwise.
YearCompareCard _card({
  MoneyType type = MoneyType.planner,
  int year = 2026,
  int first = 1,
  int last = 339,
  int? months,
  bool enough = true,
  int? savings = 30,
  int family = 5,
  int bill = 20,
  int weekend = 45,
  int cash = 10,
  int quiet = 60,
}) => YearCompareCard(
  type: type,
  year: year,
  firstDay: first,
  lastDay: last,
  months: months ?? _monthsOf(year, first, last),
  enough: enough,
  savingsPercent: savings,
  familyPercent: family,
  billPercent: bill,
  weekendPercent: weekend,
  cashPercent: cash,
  quietDays: quiet,
);

/// 1 January to 5 December 2026: 339 days, every month.
final _planner = _card();

void main() {
  test('a card goes through its code and back unchanged', () {
    final review = sampleYearReview();
    final mine = YearCompareCard.of(review.year, review.now);
    final text = mine.encode();
    // Owner decision 2027-01-02: was 'pcyear2:'.
    expect(text, startsWith('pcyear3:'));
    expect(YearCompareCard.decode(text), mine);
    expect(YearCompareCard.decode(_planner.encode()), _planner);
    // Ten days of 2026 with no income: too few to compare, and `-` for
    // savings.
    final noIncome = _card(
      type: MoneyType.balancer,
      last: 10,
      enough: false,
      savings: null,
      family: 0,
      bill: 0,
      weekend: 0,
      cash: 0,
      quiet: 0,
    );
    expect(noIncome.encode(), 'pcyear3:balancer.2026.1.10.1.-.0.0.0.0.0');
    expect(YearCompareCard.decode(noIncome.encode()), noIncome);
  });

  test('the card carries the dates its year covers', () {
    // The sample's 2026 runs 1 January to 5 December: 339 days, all
    // covered (31 + 28 + 31 + 30 + 31 + 30 + 31 + 31 + 30 + 31 + 30 + 5).
    final review = sampleYearReview();
    final mine = YearCompareCard.of(review.year, review.now);
    expect(mine.year, 2026);
    expect(mine.days, 339);
    expect(mine.firstDay, 1);
    expect(mine.lastDay, 339);
    expect(mine.from, CalendarDate(2026, 1, 1));
    expect(mine.to, CalendarDate(2026, 12, 5));
    expect(mine.months, 0xfff);
    expect(mine.enough, isTrue);
    expect(mine.hasDates, isTrue);
    expect(
      mine.encode(),
      startsWith('pcyear3:${mine.type.name}.2026.1.339.1fff.'),
    );
  });

  test('the code holds no amount or name, in 64 characters at most', () {
    final review = sampleYearReview();
    final text = YearCompareCard.of(review.year, review.now).encode();
    for (final p in [...review.now.places, ...review.now.people]) {
      expect(text, isNot(contains(p.name)));
    }
    expect(text, isNot(contains('${review.now.moneyInMinor}')));
    expect(text, isNot(contains('${review.now.moneyInMinor ~/ 100}')));
    expect(text, isNot(contains('${review.now.moneyOutMinor ~/ 100}')));
    expect(text.length, lessThanOrEqualTo(64));
    // The longest a code can be: the longest type, three-digit days and
    // every percent at 100.
    final longest = _card(
      type: MoneyType.weekendSpender,
      first: 100,
      last: 366 - 1,
      savings: 100,
      family: 100,
      bill: 100,
      weekend: 100,
      cash: 100,
      quiet: 200,
    );
    expect(longest.encode().length, lessThanOrEqualTo(64));
    expect(YearCompareCard.decode(longest.encode()), longest);
  });

  test('anything else reads as nothing', () {
    for (final bad in [
      null,
      '',
      'hello',
      // The first version holds no period: never compared.
      'pcyear1:planner.30.5.20.45.10.60',
      'pcyear2:planner.2026.339.30.5.20.45.10',
      'pcyear2:planner.2026.339.30.5.20.45.10.60.1',
      'pcyear2:spender.2026.339.30.5.20.45.10.60',
      'pcyear2:planner.2026.339.101.5.20.45.10.60',
      'pcyear2:planner.2026.367.30.5.20.45.10.60',
      'pcyear2:planner.2026.339.-3.5.20.45.10.60',
      'pcyear2:planner.2026.339.30.x.20.45.10.60',
      'pcyear2:planner.2026.339.30.5.20.45.10.0060',
      // More quiet days than days covered.
      'pcyear2:planner.2026.30.30.5.20.45.10.60',
      'pcyear2:planner.1999.339.30.5.20.45.10.60',
      // The third version: too few or too many parts.
      'pcyear3:planner.2026.1.339.1fff.30.5.20.45.10',
      'pcyear3:planner.2026.1.339.1fff.30.5.20.45.10.60.1',
      // An unknown type, a year too early.
      'pcyear3:spender.2026.1.339.1fff.30.5.20.45.10.60',
      'pcyear3:planner.1999.1.339.1fff.30.5.20.45.10.60',
      // Day 0, the first day after the last, day 366 of a 365-day year.
      'pcyear3:planner.2026.0.339.1fff.30.5.20.45.10.60',
      'pcyear3:planner.2026.340.339.1fff.30.5.20.45.10.60',
      'pcyear3:planner.2026.1.366.1fff.30.5.20.45.10.60',
      // Months field: not hex, too big, or a month outside the dates
      // (December covered in a stretch that ends in November).
      'pcyear3:planner.2026.1.300.zz.30.5.20.45.10.60',
      'pcyear3:planner.2026.1.339.2fff.30.5.20.45.10.60',
      'pcyear3:planner.2026.1.339.1FFF.30.5.20.45.10.60',
      'pcyear3:planner.2026.1.300.1fff.30.5.20.45.10.60',
      // Enough records claimed over 31 days.
      'pcyear3:planner.2026.1.31.1001.30.5.20.45.10.6',
      // More quiet days than days covered.
      'pcyear3:planner.2026.1.31.1.30.5.20.45.10.60',
      'pcyear3:planner.2026.1.339.1fff.101.5.20.45.10.60',
      'pcshare-join:abc',
      'pcyear3:${'1' * 80}',
      'pcyear2:${'1' * 80}',
    ]) {
      expect(YearCompareCard.decode(bad), isNull, reason: '$bad');
    }
    expect(YearCompareCard.isOlder('pcyear1:planner.30.5.20.45.10.60'), isTrue);
    expect(YearCompareCard.isOlder(_planner.encode()), isFalse);
  });

  test('two to three lines in common or apart, in percents only', () {
    final review = sampleYearReview();
    final mine = YearCompareCard.of(review.year, review.now);
    for (final theirs in [mine, _planner]) {
      final lines = compareLines(mine, theirs);
      expect(lines.length, inInclusiveRange(2, 3));
      for (final l in lines) {
        expect(l, isNot(contains('KES')));
      }
    }
    expect(compareLines(_planner, _planner).first, contains('both'));
  });

  test('years that cover different dates compare nothing but type', () {
    // A friend whose records cover 1 Jan to 30 Apr 2026 (120 days) against
    // 339, and one whose code is for 2025: neither is set against the
    // figures.
    final short = _card(
      last: 120,
      savings: 50,
      family: 50,
      bill: 0,
      weekend: 0,
      cash: 0,
      quiet: 10,
    );
    final lastYear = _card(
      year: 2025,
      savings: 50,
      family: 50,
      bill: 0,
      weekend: 0,
      cash: 0,
      quiet: 10,
    );
    expect(_planner.comparableWith(short), isFalse);
    expect(_planner.matchWith(short), YearMatch.typeOnly);
    expect(_planner.comparableWith(lastYear), isFalse);
    expect(compareLines(_planner, short), [
      'You are both The Planner.',
      // Owner decision 2027-01-02: was "Your records cover 339 days and
      // your friend's 120, so nothing else is compared."
      "Your records cover 1 Jan to 5 Dec and your friend's 1 Jan to 30 Apr, "
          'so nothing else is compared.',
    ]);
    expect(
      compareLines(_planner, lastYear).last,
      "Your friend's code is for 2025, yours for 2026, so nothing else is "
      'compared.',
    );
    for (final l in compareLines(_planner, short)) {
      expect(l, isNot(contains('%')));
    }
    // HX-62: the dates must match exactly. Six days apart was once "the
    // same stretch"; it is not compared, with a one-line reason.
    YearCompareCard friend(int last) =>
        _card(type: MoneyType.provider, last: last, savings: 32, quiet: 58);
    for (final (last, to) in [
      (333, '29 Nov'),
      (338, '4 Dec'),
      (340, '6 Dec'),
    ]) {
      expect(_planner.comparableWith(friend(last)), isFalse, reason: '$last');
      expect(compareLines(_planner, friend(last)), [
        // Owner decision 2027-01-02: was "Your records cover 339 days and
        // your friend's $last, so nothing else is compared."
        "Your records cover 1 Jan to 5 Dec and your friend's 1 Jan to $to, "
            'so nothing else is compared.',
      ]);
    }
    // The same dates covered: compared.
    expect(_planner.comparableWith(friend(339)), isTrue);
    expect(_planner.matchWith(friend(339)), YearMatch.figures);
    expect(
      compareLines(_planner, friend(339)),
      contains('You both saved about 31% of income.'),
    );
  });

  group('Owner decision 2027-01-02: the same dates, enough records', () {
    test('as many days over different dates are not compared', () {
      // 2 Jan to 6 Dec is 339 days, as 1 Jan to 5 Dec is.
      final shifted = _card(first: 2, last: 340);
      expect(shifted.days, _planner.days);
      expect(_planner.matchWith(shifted), YearMatch.typeOnly);
      expect(compareLines(_planner, shifted), [
        'You are both The Planner.',
        "Your records cover 1 Jan to 5 Dec and your friend's 2 Jan to 6 Dec, "
            'so nothing else is compared.',
      ]);
      // 1 Jan to 30 Jun both, one with no April and one with no June:
      // 151 days each, different months.
      final noApril = _card(last: 181, months: 0x3f & ~(1 << 3));
      final noJune = _card(last: 181, months: 0x3f & ~(1 << 5));
      expect(noApril.days, 151);
      expect(noJune.days, 151);
      expect(noApril.matchWith(noJune), YearMatch.typeOnly);
      expect(
        compareLines(noApril, noJune).last,
        "Your records and your friend's cover different months, so nothing "
        'else is compared.',
      );
      expect(YearCompareCard.decode(noApril.encode()), noApril);
    });

    test('too few records on either side compares nothing', () {
      // The sample to 28 Feb: 59 days and two months of spending.
      final review = sampleYearReview(today: CalendarDate(2026, 2, 28));
      final early = YearCompareCard.of(review.year, review.now);
      expect(early.days, 59);
      expect(early.enough, isFalse);
      expect(early.encode(), contains('.2026.1.59.3.'));
      expect(early.matchWith(_planner), YearMatch.none);
      expect(compareLines(early, _planner), [
        'Your 2026 records are too few to compare. It takes at least 90 '
            'days of records and three months of spending.',
      ]);
      expect(_planner.matchWith(early), YearMatch.none);
      expect(compareLines(_planner, early), [
        "Your friend's records are too few to compare. It takes at least 90 "
            'days of records and three months of spending.',
      ]);
      expect(compareRefusal(_planner, early), isNotNull);
      expect(compareRefusal(_planner, _planner), isNull);
      // Even the same dates: too few is too few.
      final sameButFew = _card(last: 59, enough: false);
      expect(early.matchWith(sameButFew), YearMatch.none);
      // The line is 90 days of records.
      expect(YearCompareCard.minCoveredDays, 90);
    });

    test('an older pcyear2 code compares the spending personality only', () {
      final old = YearCompareCard.decode(
        'pcyear2:planner.2026.339.30.5.20.45.10.60',
      );
      expect(old, isNotNull);
      expect(old!.hasDates, isFalse);
      expect(old.type, MoneyType.planner);
      expect(old.days, 339);
      expect(old.encode(), 'pcyear2:planner.2026.339.30.5.20.45.10.60');
      // The same 339 days and percents as mine: still only the type.
      expect(_planner.matchWith(old), YearMatch.typeOnly);
      expect(_planner.comparableWith(old), isFalse);
      expect(compareLines(_planner, old), [
        'You are both The Planner.',
        "Your friend's code has no dates, so the figures can't be matched. "
            'Only spending personalities are compared.',
      ]);
      for (final l in compareLines(_planner, old)) {
        expect(l, isNot(contains('%')));
      }
      // With too few records of my own, not even the type.
      expect(_card(last: 59, enough: false).matchWith(old), YearMatch.none);
    });

    test('a pcyear1 code is still refused', () {
      const v1 = 'pcyear1:planner.30.5.20.45.10.60';
      expect(YearCompareCard.decode(v1), isNull);
      expect(YearCompareCard.isOlder(v1), isTrue);
    });
  });
}
