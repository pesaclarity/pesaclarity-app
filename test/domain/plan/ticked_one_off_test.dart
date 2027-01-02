import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/plan/bill_placements.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart';

import '../fixtures.dart';
import 'month_plan_test.dart'
    show categories, october, paid, progressOf, school;

// SB-16, D-20 (Phase 2): a one-off ticked paid counts as paid outside the
// app for what its transactions did not pay, so it is spending and
// nothing counts twice.
MonthPlan _plan({bool ticked = true, int shillings = 5000}) => MonthPlan.build(
  month: october,
  recurring: const [],
  items: [
    BudgetItem(
      id: 41,
      month: october,
      name: 'School trip',
      categoryId: school,
      amountMinor: kes(shillings),
      kind: BudgetItemKind.oneOff,
      isPaid: ticked,
    ),
  ],
  categories: categories,
);

const _entryId = 7;

void main() {
  test('ticked with no transaction: its whole amount is paid outside and '
      'is the category\'s spending', () {
    final review = MonthReview.of(_plan(), const []);
    final school_ = progressOf(review, school);
    expect(review.paidOutsideMinor, {41: kes(5000)});
    expect(school_.actualMinor, kes(5000));
    expect(school_.lines.single.paidMinor, kes(5000));
    expect(school_.lines.single.unpaidMinor, 0);
  });

  test('a confirmed payment of 3,000 in its category: only the 2,000 left '
      'counts outside, so the category spends 5,000, not 8,000', () {
    final review = MonthReview.of(_plan(), [paid(school, 3000)]);
    expect(review.paidOutsideMinor, {41: kes(2000)});
    expect(progressOf(review, school).actualMinor, kes(5000));
  });

  test('a payment placed on it in full: nothing counts outside', () {
    final review = MonthReview.of(
      _plan(),
      [
        entry(
          at: eat(2026, 10, 15),
          amount: kes(5000),
          categoryId: school,
          categoryType: CategoryType.expense,
          id: _entryId,
        ),
      ],
      placements: BillPlacements(
        byEntry: {
          _entryId: {const BillRef.item(41): kes(5000)},
        },
      ),
    );
    expect(review.paidOutsideMinor, isEmpty);
    expect(progressOf(review, school).actualMinor, kes(5000));
  });

  test('not ticked: nothing counts outside, and it is still owed', () {
    final review = MonthReview.of(_plan(ticked: false), const []);
    expect(review.paidOutsideMinor, isEmpty);
    expect(progressOf(review, school).lines.single.unpaidMinor, kes(5000));
  });
}
