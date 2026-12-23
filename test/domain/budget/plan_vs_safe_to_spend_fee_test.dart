// E9: the same day-to-day budget is left at different amounts on Plan and
// on Home: Safe to spend takes each payment's transaction cost off the
// budget (dayToDaySpendOf), Plan's category actual does not (_actualOf).
//
// Owner decision (23 Dec 2026): keep today's behaviour; Safe to spend is
// not changed. This pins both figures so neither moves unnoticed.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/budget/safe_to_spend.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

void main() {
  test(
    'Safe to spend counts the fee against a day-to-day budget; Plan does not',
    () {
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
          PlanCategory(
            id: 3,
            type: CategoryType.expense,
            isDailySpending: true,
          ),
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
      // Owner decision (23 Dec 2026): the reviewer expected these to agree;
      // today's figures are kept.
      expect(plan3.leftMinor, kes(4000));
      expect(safe.leftThisMonthMinor, kes(3977));
    },
  );
}
