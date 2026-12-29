import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/health/health_index.dart';
import 'package:pesaclarity/src/domain/health/health_inputs.dart';
import 'package:pesaclarity/src/domain/insights/leakage.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/plan/bill_placements.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart';
import 'package:pesaclarity/src/domain/plan/plan_payment.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../books/journal_test.dart' as messy;
import '../fixtures.dart';

const salary = 1;
const rent = 2;
const food = 3;
const power = 4;
const loan = 5;
const savings = 6;

const categories = [
  PlanCategory(id: salary, type: CategoryType.income),
  PlanCategory(id: rent, type: CategoryType.expense),
  PlanCategory(id: food, type: CategoryType.expense, isDailySpending: true),
  PlanCategory(id: power, type: CategoryType.expense),
  PlanCategory(id: loan, type: CategoryType.debt),
  PlanCategory(id: savings, type: CategoryType.savings),
];

final october = YearMonth(2026, 10);

RecurringBill monthly(int id, int categoryId, int shillings, int day) =>
    RecurringBill(
      id: id,
      name: 'Bill $id',
      categoryId: categoryId,
      amountMinor: kes(shillings),
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 1, day),
    );

final plan = MonthPlan.build(
  month: october,
  recurring: [
    monthly(1, salary, 100000, 25),
    monthly(2, rent, 25000, 5),
    monthly(3, food, 15000, 1),
    monthly(4, power, 2000, 20),
    monthly(5, loan, 10000, 10),
    monthly(6, savings, 8000, 26),
  ],
  items: const [],
  categories: categories,
);

LedgerEntry paid(
  int categoryId,
  int shillings,
  DateTime at, {
  CategoryType type = CategoryType.expense,
  bool daily = false,
  int fee = 0,
}) => entry(
  at: at,
  amount: kes(shillings),
  categoryId: categoryId,
  categoryType: type,
  isDailySpending: daily,
  fee: fee,
);

final history = [
  // Late September: outside the month, so neither income nor a bill payment.
  paid(rent, 25000, eat(2026, 9, 30)),
  inflow(
    at: eat(2026, 10, 25),
    amount: kes(100000),
    categoryId: salary,
    categoryType: CategoryType.income,
  ),
  paid(rent, 25000, eat(2026, 10, 4), fee: kes(30)),
  paid(loan, 10000, eat(2026, 10, 12), type: CategoryType.debt),
  paid(power, 2000, eat(2026, 10, 20, 23)),
  paid(food, 18000, eat(2026, 10, 15), daily: true),
  paid(savings, 8000, eat(2026, 10, 26), type: CategoryType.savings),
  entry(at: eat(2026, 10, 16), amount: kes(3000), leakType: LeakType.lifestyle),
  inflow(
    at: eat(2026, 10, 2, 8),
    amount: kes(300),
    kind: TransactionKind.fulizaDraw,
  ),
  inflow(
    at: eat(2026, 10, 2, 18),
    amount: kes(200),
    kind: TransactionKind.fulizaDraw,
  ),
  inflow(
    at: eat(2026, 10, 3),
    amount: kes(500),
    kind: TransactionKind.fulizaDraw,
  ),
  entry(
    at: eat(2026, 10, 25, 13),
    amount: kes(1010),
    kind: TransactionKind.fulizaRepayment,
  ),
];

void main() {
  group('HealthInputs.forMonth', () {
    test('reads each measure from the ledger and the plan', () {
      final inputs = HealthInputs.forMonth(
        plan: plan,
        history: history,
        savingsBalanceMinor: kes(104000),
      );
      expect(inputs.month, october);
      expect(inputs.incomeMinor, kes(100000));
      // The Fuliza repayment's message does not say what is left, so the
      // 10 it paid beyond the draws is unexplained, not a fee (audit D1;
      // this counted + 10, the defect).
      expect(inputs.spendingMinor, kes(25000 + 2000 + 18000 + 3000 + 30));
      expect(inputs.billsDue, 3);
      expect(inputs.billsPaidOnTime, 2);
      expect(inputs.essentialsMinor, kes(25000 + 15000 + 2000 + 10000));
      expect(inputs.savingsBalanceMinor, kes(104000));
      expect(inputs.savedMinor, kes(8000));
      expect(inputs.debtPaymentsMinor, kes(10000 + 1000));
      expect(inputs.overdraftDays, 2);
      // D-L: fees and leak-type payees are not leakage; none is confirmed.
      expect(inputs.leakageMinor, 0);
      expect(inputs.plannedCategories, 3);
      expect(inputs.categoriesWithinBudget, 2);
    });

    test('scores the month end to end', () {
      final index = HealthIndex.compute(
        HealthInputs.forMonth(
          plan: plan,
          history: history,
          savingsBalanceMinor: kes(104000),
        ),
      );
      expect(index.score, 77);
      expect(index.band, HealthBand.healthy);
      expect(index.weakestPillar, HealthPillar.save);
      final action = index.bestAction!;
      expect(action.indicator, HealthIndicator.savingsRate);
      expect(action.gainPoints, 7);
      expect(
        action.message,
        'Save KES 12,000 more a month to reach 20% of income.',
      );
    });

    test('judges only bills due by asOf', () {
      final inputs = HealthInputs.forMonth(
        plan: plan,
        history: history,
        asOf: CalendarDate(2026, 10, 8),
      );
      expect(inputs.billsDue, 1);
      expect(inputs.billsPaidOnTime, 1);
    });

    test('a bill paid in parts is on time only once fully paid', () {
      final inputs = HealthInputs.forMonth(
        plan: plan,
        history: [
          paid(rent, 20000, eat(2026, 10, 3)),
          paid(rent, 5000, eat(2026, 10, 6)),
        ],
        asOf: CalendarDate(2026, 10, 8),
      );
      expect(inputs.billsDue, 1);
      expect(inputs.billsPaidOnTime, 0);
    });

    test('a bill marked paid by its due date is paid on time', () {
      // Rent (due 5 Oct) marked paid on 4 Oct with no message yet.
      final inputs = HealthInputs.forMonth(
        plan: plan,
        history: const [],
        asOf: CalendarDate(2026, 10, 8),
        markedPaid: [
          MarkedPaidBill(
            categoryId: rent,
            paidOn: CalendarDate(2026, 10, 4),
            amountMinor: kes(25000),
          ),
        ],
      );
      expect(inputs.billsDue, 1);
      expect(inputs.billsPaidOnTime, 1);
    });

    test('Phase 1, S3: a placed payment counts on time from its own date', () {
      // Water (due 5 Oct) and Electricity (due 20 Oct) share one category.
      // 3,000 paid on 18 Oct: placed in full on Electricity it is on time;
      // Water, due 5 Oct, is paid late or not at all.
      final shared = MonthPlan.build(
        month: october,
        recurring: [
          RecurringBill(
            id: 11,
            name: 'Water',
            categoryId: power,
            amountMinor: kes(1000),
            frequency: RecurrenceFrequency.monthly,
            startDate: CalendarDate(2026, 1, 5),
          ),
          RecurringBill(
            id: 12,
            name: 'Electricity',
            categoryId: power,
            amountMinor: kes(3000),
            frequency: RecurrenceFrequency.monthly,
            startDate: CalendarDate(2026, 1, 20),
          ),
        ],
        items: const [],
        categories: categories,
      );
      final kplc = entry(
        id: 40,
        at: eat(2026, 10, 18),
        amount: kes(3000),
        categoryId: power,
        categoryType: CategoryType.expense,
      );
      HealthInputs placedOn(BillRef bill) => HealthInputs.forMonth(
        plan: shared,
        history: [kplc],
        asOf: CalendarDate(2026, 10, 25),
        placed: BillPlacements(
          byEntry: {
            40: {bill: kes(1000)},
          },
        ),
      );
      final onPower = placedOn(
        BillRef.recurring(12, CalendarDate(2026, 10, 20)),
      );
      expect(onPower.billsDue, 2);
      expect(onPower.billsPaidOnTime, 0, reason: '1,000 of 3,000 placed');
      // Placed on Water, the 18 Oct payment pays it after its 5 Oct due date.
      final onWater = placedOn(
        BillRef.recurring(11, CalendarDate(2026, 10, 5)),
      );
      expect(onWater.billsPaidOnTime, 0);
      final full = HealthInputs.forMonth(
        plan: shared,
        history: [kplc],
        asOf: CalendarDate(2026, 10, 25),
        placed: BillPlacements(
          byEntry: {
            40: {BillRef.recurring(12, CalendarDate(2026, 10, 20)): kes(3000)},
          },
        ),
      );
      expect(full.billsPaidOnTime, 1);
    });

    test('a bill marked paid after its due date is late', () {
      final inputs = HealthInputs.forMonth(
        plan: plan,
        history: const [],
        asOf: CalendarDate(2026, 10, 8),
        markedPaid: [
          MarkedPaidBill(
            categoryId: rent,
            paidOn: CalendarDate(2026, 10, 7),
            amountMinor: kes(25000),
          ),
        ],
      );
      expect(inputs.billsDue, 1);
      expect(inputs.billsPaidOnTime, 0);
    });

    test('with no plan, essentials come from what was spent', () {
      final empty = MonthPlan.build(
        month: october,
        recurring: const [],
        items: const [],
        categories: categories,
      );
      final inputs = HealthInputs.forMonth(plan: empty, history: history);
      expect(
        inputs.essentialsMinor,
        // + 30 of fees; not the 10 the Fuliza repayment paid beyond the
        // draws (audit D1; this counted 40).
        kes(25000 + 2000 + 18000 + 3000 + 30 + 11000),
      );
      expect(inputs.billsDue, 0);
      expect(inputs.plannedCategories, 0);
    });

    test('a month with no history is all zeros', () {
      final inputs = HealthInputs.forMonth(plan: plan, history: const []);
      expect(inputs.incomeMinor, 0);
      expect(inputs.spendingMinor, 0);
      expect(inputs.billsDue, 3);
      expect(inputs.billsPaidOnTime, 0);
      expect(inputs.overdraftDays, 0);
      expect(inputs.plannedCategories, 3);
      expect(inputs.categoriesWithinBudget, 3);
    });

    test('ignores other currencies', () {
      final inputs = HealthInputs.forMonth(
        plan: plan,
        history: [
          inflow(at: eat(2026, 10, 5), amount: 100000, currency: 'USD'),
        ],
      );
      expect(inputs.incomeMinor, 0);
    });
  });

  test('with the journal, leakage and fees match Insights', () {
    final history = messy.messyMonth();
    final journal = JournalBalances.ofRecords(
      messy.accounts,
      history,
      categories: messy.categories,
    );
    final november = YearMonth(2026, 11);
    final plan = MonthPlan.build(
      month: november,
      recurring: const [],
      items: const [],
      categories: categories,
    );
    final insights = LeakageBreakdown.of(
      history,
      from: november.startInstant,
      to: november.endInstant,
      journal: journal,
    );
    final withJournal = HealthInputs.forMonth(
      plan: plan,
      history: history,
      journal: journal,
    );
    final messagesOnly = HealthInputs.forMonth(plan: plan, history: history);
    expect(withJournal.leakageMinor, insights.totalMinor);
    // Fuliza charges count in financial costs and in spending, never in
    // leakage (D-L). Only evidenced charges count, so the journal and the
    // messages agree: the 5 and 15 the balances alone suggested are gaps
    // (audit D2, D8; this expected them to count).
    expect(withJournal.leakageMinor, messagesOnly.leakageMinor);
    expect(
      insights.costsMinor -
          LeakageBreakdown.of(
            history,
            from: november.startInstant,
            to: november.endInstant,
          ).costsMinor,
      0,
    );
    expect(withJournal.spendingMinor - messagesOnly.spendingMinor, 0);
  });
}
