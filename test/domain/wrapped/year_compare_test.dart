import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/wrapped/money_type.dart';
import 'package:pesaclarity/src/domain/wrapped/year_compare.dart';

import '../../helpers/year_review_sample.dart';

const _planner = YearCompareCard(
  type: MoneyType.planner,
  year: 2026,
  days: 339,
  savingsPercent: 30,
  familyPercent: 5,
  billPercent: 20,
  weekendPercent: 45,
  cashPercent: 10,
  quietDays: 60,
);

void main() {
  test('a card goes through its code and back unchanged', () {
    final review = sampleYearReview();
    final mine = YearCompareCard.of(review.year, review.now);
    final text = mine.encode();
    expect(text, startsWith('pcyear2:'));
    expect(YearCompareCard.decode(text), mine);
    expect(YearCompareCard.decode(_planner.encode()), _planner);
    const noIncome = YearCompareCard(
      type: MoneyType.balancer,
      year: 2026,
      days: 10,
      savingsPercent: null,
      familyPercent: 0,
      billPercent: 0,
      weekendPercent: 0,
      cashPercent: 0,
      quietDays: 0,
    );
    expect(YearCompareCard.decode(noIncome.encode()), noIncome);
  });

  test('the card carries the days its year covers', () {
    // The sample's 2026 runs 1 January to 5 December: 339 days, all
    // covered (31 + 28 + 31 + 30 + 31 + 30 + 31 + 31 + 30 + 31 + 30 + 5).
    final review = sampleYearReview();
    final mine = YearCompareCard.of(review.year, review.now);
    expect(mine.year, 2026);
    expect(mine.days, 339);
  });

  test('the code holds no amount or name', () {
    final review = sampleYearReview();
    final text = YearCompareCard.of(review.year, review.now).encode();
    for (final p in [...review.now.places, ...review.now.people]) {
      expect(text, isNot(contains(p.name)));
    }
    expect(text, isNot(contains('${review.now.moneyInMinor}')));
    expect(text, isNot(contains('${review.now.moneyInMinor ~/ 100}')));
    expect(text.length, lessThan(64));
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
      'pcshare-join:abc',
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

  test('years that cover different stretches compare nothing but type', () {
    // A friend whose records cover 120 days of 2026 against 339, and one
    // whose code is for 2025: neither is set against the figures.
    const short = YearCompareCard(
      type: MoneyType.planner,
      year: 2026,
      days: 120,
      savingsPercent: 50,
      familyPercent: 50,
      billPercent: 0,
      weekendPercent: 0,
      cashPercent: 0,
      quietDays: 10,
    );
    const lastYear = YearCompareCard(
      type: MoneyType.planner,
      year: 2025,
      days: 339,
      savingsPercent: 50,
      familyPercent: 50,
      billPercent: 0,
      weekendPercent: 0,
      cashPercent: 0,
      quietDays: 10,
    );
    expect(_planner.comparableWith(short), isFalse);
    expect(_planner.comparableWith(lastYear), isFalse);
    expect(compareLines(_planner, short), [
      'You are both The Planner.',
      "Your records cover 339 days and your friend's 120, so nothing else "
          'is compared.',
    ]);
    expect(
      compareLines(_planner, lastYear).last,
      "Your friend's code is for 2025, yours for 2026, so nothing else is "
      'compared.',
    );
    for (final l in compareLines(_planner, short)) {
      expect(l, isNot(contains('%')));
    }
    // HX-62: covered days must match exactly. Six days apart was once
    // "the same stretch"; now it is not compared, with a one-line reason.
    YearCompareCard friend(int days) => YearCompareCard(
      type: MoneyType.provider,
      year: 2026,
      days: days,
      savingsPercent: 32,
      familyPercent: 5,
      billPercent: 20,
      weekendPercent: 45,
      cashPercent: 10,
      quietDays: 58,
    );
    for (final days in [333, 338, 340]) {
      expect(_planner.comparableWith(friend(days)), isFalse, reason: '$days');
      expect(compareLines(_planner, friend(days)), [
        "Your records cover 339 days and your friend's $days, so nothing "
            'else is compared.',
      ]);
    }
    // The same days covered: compared.
    expect(_planner.comparableWith(friend(339)), isTrue);
    expect(
      compareLines(_planner, friend(339)),
      contains('You both saved about 31% of income.'),
    );
  });
}
