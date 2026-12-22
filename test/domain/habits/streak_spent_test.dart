import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/habits/within_daily_amount.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

const rent = 1;
const groceries = 2;
const transport = 3;
const eatingOut = 4;

final november = YearMonth(2026, 11);

RecurringBill monthly(int id, int categoryId, int shillings) => RecurringBill(
  id: id,
  name: 'Bill $id',
  categoryId: categoryId,
  amountMinor: kes(shillings),
  frequency: RecurrenceFrequency.monthly,
  startDate: CalendarDate(2026, 1, 1),
);

/// Rent scheduled; groceries KES 15,000 and transport KES 6,000 a month as
/// day-to-day budgets: KES 500 and KES 200 a day over November's 30 days.
/// Eating out is day-to-day with no budget.
final plan = MonthPlan.build(
  month: november,
  recurring: [
    monthly(1, rent, 25000),
    monthly(2, groceries, 15000),
    monthly(3, transport, 6000),
  ],
  items: const [],
  categories: const [
    PlanCategory(id: rent, type: CategoryType.expense),
    PlanCategory(
      id: groceries,
      type: CategoryType.expense,
      isDailySpending: true,
    ),
    PlanCategory(
      id: transport,
      type: CategoryType.expense,
      isDailySpending: true,
    ),
    PlanCategory(
      id: eatingOut,
      type: CategoryType.expense,
      isDailySpending: true,
    ),
  ],
);

final day = CalendarDate(2026, 11, 10);

int spentOn(List<Object> spends) =>
    streakSpent(
      [
        for (final (i, s) in spends.indexed)
          switch (s) {
            (final int category, final int shillings) => entry(
              id: i + 1,
              at: eat(2026, 11, 10, 9 + i),
              amount: kes(shillings),
              categoryId: category,
              categoryType: CategoryType.expense,
            ),
            (final int category, final int shillings, final int fee) => entry(
              id: i + 1,
              at: eat(2026, 11, 10, 9 + i),
              amount: kes(shillings),
              fee: kes(fee),
              categoryId: category,
              categoryType: CategoryType.expense,
            ),
            _ => throw ArgumentError(s),
          },
      ],
      plans: {november: plan},
    )[day] ??
    0;

void main() {
  test('small groceries within their share of the day do not count', () {
    // Three small buys: KES 450 against a KES 500 share.
    expect(spentOn([(groceries, 200), (groceries, 150), (groceries, 100)]), 0);
  });

  test('groceries past their share count only past it', () {
    expect(spentOn([(groceries, 3000)]), kes(2500));
  });

  test('each budget has its own share', () {
    // Groceries 600 (100 past 500), transport 150 (within 200).
    expect(spentOn([(groceries, 600), (transport, 150)]), kes(100));
  });

  test('rent the plan schedules does not count', () {
    expect(spentOn([(rent, 25000)]), 0);
  });

  test('spending with no budget counts in full', () {
    expect(spentOn([(eatingOut, 400)]), kes(400));
    expect(spentOn([(eatingOut, 400), (groceries, 300)]), kes(400));
  });

  test('fees count in full, even on groceries', () {
    expect(spentOn([(groceries, 300, 7)]), kes(7));
  });

  test('a month with no plan counts everything', () {
    final spent = streakSpent([
      entry(
        at: eat(2026, 11, 10, 9),
        amount: kes(300),
        categoryId: groceries,
        categoryType: CategoryType.expense,
      ),
    ], plans: const {});
    expect(spent[day], kes(300));
  });
}
