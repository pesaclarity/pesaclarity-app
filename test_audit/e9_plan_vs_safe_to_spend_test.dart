// E9: the same day-to-day budget is left at different amounts on Plan and
// on Home: Safe to spend takes each payment's transaction cost off the
// budget (dayToDaySpendOf), Plan's category actual does not (_actualOf).
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/budget/safe_to_spend.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../test/domain/fixtures.dart';

void main() {
  test('Plan and Safe to spend agree on what a day-to-day budget has left', () {
    final month = YearMonth(2026, 11);
    final plan = MonthPlan.build(
      month: month,
      recurring: const [],
      items: [
        BudgetItem(
          month: month,
          name: 'Food',
          categoryId: 3,
          amountMinor: kes(5000),
          kind: BudgetItemKind.oneOff,
        ),
      ],
      categories: const [
        PlanCategory(id: 3, type: CategoryType.expense, isDailySpending: true),
      ],
    );
    final entries = [
      entry(
        at: eat(2026, 11, 5),
        amount: kes(1000),
        fee: kes(23),
        kind: TransactionKind.paybill,
        categoryId: 3,
        categoryType: CategoryType.expense,
        isDailySpending: true,
      ),
    ];
    final plan3 = MonthReview.of(
      plan,
      entries,
    ).categories.singleWhere((c) => c.categoryId == 3);
    final safe = SafeToSpend.calculate(
      budgetMinor: plan.dayToDayBudgetMinor,
      entries: entries,
      today: CalendarDate(2026, 11, 20),
    );
    expect(plan.dayToDayBudgetMinor, kes(5000));
    expect(
      plan3.leftMinor,
      safe.leftThisMonthMinor,
      reason:
          'Plan left ${plan3.leftMinor / 100}, '
          'Home left ${safe.leftThisMonthMinor / 100}',
    );
  });
}
