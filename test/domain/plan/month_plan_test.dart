import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

const salary = 1;
const rent = 2;
const food = 3;
const power = 4;
const loan = 5;
const savings = 6;
const school = 7;

const categories = [
  PlanCategory(id: salary, type: CategoryType.income),
  PlanCategory(id: rent, type: CategoryType.expense),
  PlanCategory(id: food, type: CategoryType.expense, isDailySpending: true),
  PlanCategory(id: power, type: CategoryType.expense),
  PlanCategory(id: loan, type: CategoryType.debt),
  PlanCategory(id: savings, type: CategoryType.savings),
  PlanCategory(id: school, type: CategoryType.expense),
];

final october = YearMonth(2026, 10);

RecurringBill monthly(int id, int categoryId, int shillings, {int day = 1}) =>
    RecurringBill(
      id: id,
      name: 'Bill $id',
      categoryId: categoryId,
      amountMinor: kes(shillings),
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 1, day),
    );

final recurring = [
  monthly(1, salary, 120000, day: 25),
  monthly(2, rent, 25000, day: 5),
  monthly(3, food, 15000),
  monthly(4, power, 2000, day: 20),
  monthly(5, loan, 10000, day: 10),
  monthly(6, savings, 8000, day: 26),
];

MonthPlan octoberPlan([List<BudgetItem> items = const []]) => MonthPlan.build(
  month: october,
  recurring: recurring,
  items: items,
  categories: categories,
);

LedgerEntry paid(
  int categoryId,
  int shillings, {
  DateTime? at,
  CategoryType type = CategoryType.expense,
  bool daily = false,
}) => entry(
  at: at ?? eat(2026, 10, 15),
  amount: kes(shillings),
  categoryId: categoryId,
  categoryType: type,
  isDailySpending: daily,
);

CategoryProgress progressOf(MonthReview review, int? categoryId) =>
    review.categories.singleWhere((c) => c.categoryId == categoryId);

void main() {
  group('MonthPlan.build', () {
    test(
      'combines recurring lines with this month\'s one-offs and arrears',
      () {
        final plan = octoberPlan([
          BudgetItem(
            id: 1,
            month: october,
            name: 'School trip',
            categoryId: school,
            amountMinor: kes(3500),
            kind: BudgetItemKind.oneOff,
          ),
          BudgetItem(
            id: 2,
            month: october,
            name: 'Rent',
            categoryId: rent,
            amountMinor: kes(5000),
            kind: BudgetItemKind.carriedArrears,
          ),
          BudgetItem(
            id: 3,
            month: october.next,
            name: 'Not this month',
            amountMinor: kes(999),
            kind: BudgetItemKind.oneOff,
          ),
        ]);

        expect(plan.lines, hasLength(8));
        expect(
          plan.lines.map((l) => l.source).toSet(),
          PlanLineSource.values.toSet(),
        );
        expect(plan.expectedIncomeMinor, kes(120000));
        expect(
          plan.plannedOutgoingMinor,
          kes(25000 + 15000 + 2000 + 10000 + 8000 + 3500 + 5000),
        );
        expect(plan.dayToDayBudgetMinor, kes(15000));
        expect(plan.plannedByType, {
          CategoryType.expense: kes(25000 + 15000 + 2000 + 3500 + 5000),
          CategoryType.debt: kes(10000),
          CategoryType.savings: kes(8000),
        });
        final rentLine = plan.lines.firstWhere(
          (l) => l.sourceId == 2 && l.source == PlanLineSource.recurring,
        );
        expect(rentLine.dueDate, CalendarDate(2026, 10, 5));
      },
    );

    test('an empty plan is all zeros', () {
      final plan = MonthPlan.build(
        month: october,
        recurring: const [],
        items: const [],
        categories: const [],
      );
      expect(plan.lines, isEmpty);
      expect(plan.expectedIncomeMinor, 0);
      expect(plan.plannedOutgoingMinor, 0);
      expect(MonthReview.of(plan, const []).categories, isEmpty);
    });
  });

  group('MonthReview', () {
    test('labels each category Done, In progress or Over', () {
      final review = MonthReview.of(octoberPlan(), [
        paid(rent, 25000),
        paid(food, 9000, daily: true),
        paid(power, 2300),
      ]);

      expect(progressOf(review, rent).status, PlanStatus.done);
      expect(progressOf(review, food).status, PlanStatus.inProgress);
      expect(progressOf(review, food).leftMinor, kes(6000));
      expect(progressOf(review, power).status, PlanStatus.over);
      expect(progressOf(review, loan).status, PlanStatus.inProgress);
      expect(PlanStatus.values.map((s) => s.label), [
        'Done',
        'In progress',
        'Over',
      ]);
    });

    test('counts debt payments and savings against their categories', () {
      final review = MonthReview.of(octoberPlan(), [
        paid(loan, 10000, type: CategoryType.debt),
        paid(savings, 8000, type: CategoryType.savings),
      ]);
      expect(progressOf(review, loan).status, PlanStatus.done);
      expect(progressOf(review, savings).status, PlanStatus.done);
    });

    test('leaves out paying back a family or friend loan', () {
      final family = LedgerEntry(
        id: 900,
        accountId: 1,
        occurredAt: eat(2026, 10, 12),
        amountMinor: kes(4000),
        direction: TransactionDirection.outflow,
        kind: TransactionKind.sent,
        categoryId: loan,
        categoryType: CategoryType.debt,
        repaysFamilyLoan: true,
      );
      final review = MonthReview.of(octoberPlan(), [
        family,
        paid(loan, 6000, type: CategoryType.debt),
      ]);
      // Only the bank, SACCO or app loan's 6,000 counts.
      expect(progressOf(review, loan).actualMinor, kes(6000));
      expect(progressOf(review, loan).status, PlanStatus.inProgress);
      expect(
        MonthReview.of(octoberPlan(), [
          family,
        ]).categories.where((c) => c.categoryId == loan && c.actualMinor != 0),
        isEmpty,
      );
    });

    test('money moved into a savings account meets the Savings line', () {
      // Out of M-Pesa into the person's own savings account, both halves:
      // an own transfer, filed under Savings by where it went.
      final out = entry(
        kind: TransactionKind.paybill,
        at: eat(2026, 10, 26),
        amount: kes(8000),
        categoryId: savings,
        categoryType: CategoryType.savings,
        transferPairId: 2,
      );
      final into = inflow(
        kind: TransactionKind.bank,
        at: eat(2026, 10, 26),
        amount: kes(8000),
        accountId: 2,
      ).copyWith(transferPairId: out.id);
      final review = MonthReview.of(octoberPlan(), [out, into]);
      final line = progressOf(review, savings);
      expect(line.actualMinor, kes(8000));
      expect(line.status, PlanStatus.done);
      // Nothing else moves: the money arriving in savings is no line's.
      expect(
        review.categories.where((c) => c.categoryId != savings),
        everyElement(
          predicate<CategoryProgress>((c) => c.actualMinor == 0, 'unmet'),
        ),
      );
      expect(review.categories.where((c) => c.categoryId == null), isEmpty);
    });

    test('money taken back out of savings leaves the line as it was', () {
      final review = MonthReview.of(octoberPlan(), [
        paid(savings, 3000, type: CategoryType.savings),
        // Back from the savings account to M-Pesa, as an own transfer.
        inflow(
          at: eat(2026, 10, 27),
          amount: kes(1000),
          categoryId: savings,
          categoryType: CategoryType.savings,
        ).copyWith(transferPairId: 99),
      ]);
      expect(progressOf(review, savings).actualMinor, kes(3000));
    });

    test('shows unplanned spending as Over, including Uncategorised', () {
      final review = MonthReview.of(octoberPlan(), [
        paid(school, 1200),
        entry(at: eat(2026, 10, 3), amount: kes(450)),
      ]);
      expect(progressOf(review, school).status, PlanStatus.over);
      final uncategorised = progressOf(review, null);
      expect(uncategorised.actualMinor, kes(450));
      expect(uncategorised.status, PlanStatus.over);
      expect(review.categories.last.categoryId, isNull);
    });

    test('a one-off marked paid is Done without a matching transaction', () {
      final review = MonthReview.of(
        octoberPlan([
          BudgetItem(
            id: 1,
            month: october,
            name: 'Uniform',
            categoryId: school,
            amountMinor: kes(4000),
            kind: BudgetItemKind.oneOff,
            isPaid: true,
          ),
        ]),
        const [],
      );
      expect(progressOf(review, school).status, PlanStatus.done);
      expect(
        review.arrearsToCarry.where((a) => a.categoryId == school),
        isEmpty,
      );
    });

    test(
      'only counts this Nairobi month, net of refunds, without transfers',
      () {
        final review = MonthReview.of(octoberPlan(), [
          paid(food, 1000, daily: true, at: eat(2026, 10, 1, 0)),
          paid(food, 1000, daily: true, at: eat(2026, 9, 30, 23, 59)),
          paid(food, 1000, daily: true, at: eat(2026, 11, 1, 0)),
          inflow(
            kind: TransactionKind.reversal,
            at: eat(2026, 10, 2),
            amount: kes(200),
            categoryId: food,
            categoryType: CategoryType.expense,
          ),
          entry(
            at: eat(2026, 10, 3),
            amount: kes(5000),
            categoryId: food,
            transferPairId: 99,
          ),
          entry(
            kind: TransactionKind.fulizaRepayment,
            at: eat(2026, 10, 4),
            amount: kes(505),
          ),
          entry(
            at: eat(2026, 10, 4),
            amount: 5000,
            categoryId: food,
            isDailySpending: true,
            currency: 'USD',
          ),
        ]);
        expect(progressOf(review, food).actualMinor, kes(800));
        expect(review.categories.where((c) => c.categoryId == null), isEmpty);
      },
    );
  });

  group('arrears', () {
    test('pays arrears first and carries the unpaid part forward', () {
      final review = MonthReview.of(
        octoberPlan([
          // Changed for Phase 1, SB-6b: arrears carry their bill's name
          // (arrearsToCarry), so these are Bill 2's own arrears; another
          // bill's arrears no longer take a payment by date alone.
          BudgetItem(
            id: 9,
            month: october,
            name: 'Bill 2',
            categoryId: rent,
            amountMinor: kes(5000),
            kind: BudgetItemKind.carriedArrears,
          ),
        ]),
        [paid(rent, 20000)],
      );
      final rentProgress = progressOf(review, rent);
      expect(rentProgress.lines.first.line.source, PlanLineSource.arrears);
      expect(rentProgress.lines.first.isPaid, isTrue);
      expect(rentProgress.status, PlanStatus.inProgress);

      final carried = review.arrearsToCarry.singleWhere(
        (a) => a.categoryId == rent,
      );
      expect(carried.month, YearMonth(2026, 11));
      expect(carried.kind, BudgetItemKind.carriedArrears);
      expect(carried.amountMinor, kes(10000));
      expect(carried.name, 'Bill 2');
    });

    test(
      'carries bills, debts and uncategorised lines, not budgets or savings',
      () {
        final review = MonthReview.of(
          octoberPlan([
            BudgetItem(
              month: october,
              name: 'Uncategorised bill',
              amountMinor: kes(700),
              kind: BudgetItemKind.oneOff,
            ),
          ]),
          [paid(rent, 25000), paid(power, 500)],
        );
        final carried = {
          for (final a in review.arrearsToCarry) a.categoryId: a.amountMinor,
        };
        expect(carried, {power: kes(1500), loan: kes(10000), null: kes(700)});
      },
    );

    test('carries December arrears into January', () {
      final december = MonthReview.of(
        MonthPlan.build(
          month: YearMonth(2026, 12),
          recurring: recurring,
          items: const [],
          categories: categories,
        ),
        const [],
      );
      expect(december.arrearsToCarry.map((a) => a.month).toSet(), {
        YearMonth(2027, 1),
      });
    });

    test('arrears appear in the next month\'s plan', () {
      final carried = MonthReview.of(octoberPlan(), [
        paid(rent, 25000),
        paid(power, 2000),
      ]).arrearsToCarry;
      final november = MonthPlan.build(
        month: october.next,
        recurring: recurring,
        items: carried,
        categories: categories,
      );
      final arrears = november.lines.where(
        (l) => l.source == PlanLineSource.arrears,
      );
      expect(arrears.map((l) => l.amountMinor), [kes(10000)]);
      expect(
        november.plannedOutgoingMinor,
        octoberPlan().plannedOutgoingMinor + kes(10000),
      );
    });
  });

  group('payeeSpending', () {
    LedgerEntry at(
      int category,
      int shillings,
      String? payee, {
      int month = 10,
      int day = 15,
    }) => entry(
      at: eat(2026, month, day),
      amount: kes(shillings),
      categoryId: category,
      categoryType: CategoryType.expense,
      payeeName: payee,
    );

    test('groups each category by payee, largest first, with counts', () {
      final spend = payeeSpending(october, [
        at(food, 300, 'Java House'),
        at(food, 450, 'Kenchic Inn'),
        at(food, 200, 'Java House'),
        at(food, 100, null),
        at(rent, 25000, 'Landlord'),
      ]);
      final eating = spend[food]!;
      expect(eating.map((p) => p.name), [
        'Java House',
        'Kenchic Inn',
        unnamedPayee,
      ]);
      expect(eating.first.amountMinor, kes(500));
      expect(eating.first.count, 2);
      expect(spend[rent]!.single.amountMinor, kes(25000));
    });

    test('adds up to the category actual and leaves out other months', () {
      final entries = [
        at(food, 300, 'Java House'),
        at(food, 700, 'Naivas'),
        at(food, 999, 'Naivas', month: 9, day: 30),
      ];
      final spend = payeeSpending(october, entries);
      final review = MonthReview.of(octoberPlan(), entries);
      expect(
        spend[food]!.fold(0, (s, p) => s + p.amountMinor),
        progressOf(review, food).actualMinor,
      );
    });

    test('leaves out a payee whose refund cancels what they took', () {
      final spend = payeeSpending(october, [
        at(food, 300, 'Java House'),
        at(food, 200, 'Shop'),
        inflow(
          at: eat(2026, 10, 16),
          amount: kes(200),
          kind: TransactionKind.reversal,
          categoryId: food,
          categoryType: CategoryType.expense,
          payeeName: 'Shop',
        ),
      ]);
      expect(spend[food]!.map((p) => p.name), ['Java House']);
    });
  });

  group('moves between budgets', () {
    const eating = 8;
    final withEating = [
      ...categories,
      const PlanCategory(
        id: eating,
        type: CategoryType.expense,
        isDailySpending: true,
      ),
    ];
    MonthPlan planWith(List<BudgetMove> moves) => MonthPlan.build(
      month: october,
      recurring: [...recurring, monthly(7, eating, 2000)],
      items: const [],
      categories: withEating,
      moves: moves,
    );
    BudgetMove move(int from, int to, int shillings, {YearMonth? month}) =>
        BudgetMove(
          month: month ?? october,
          fromCategoryId: from,
          toCategoryId: to,
          amountMinor: kes(shillings),
        );

    test('shift planned money this month and keep the totals', () {
      final before = planWith(const []);
      final after = planWith([move(food, eating, 400)]);
      expect(after.movedInto(food), -kes(400));
      expect(after.movedInto(eating), kes(400));
      expect(after.dayToDayBudgetMinor, before.dayToDayBudgetMinor);
      expect(after.plannedOutgoingMinor, before.plannedOutgoingMinor);

      final review = MonthReview.of(after, [
        paid(eating, 2300, daily: true),
        paid(food, 14000, daily: true),
      ]);
      expect(progressOf(review, eating).plannedMinor, kes(2400));
      expect(progressOf(review, eating).status, PlanStatus.inProgress);
      expect(progressOf(review, food).plannedMinor, kes(14600));
      expect(review.plannedMinor, MonthReview.of(before, []).plannedMinor);
    });

    test('a budget is over against what is left after moving out', () {
      final review = MonthReview.of(planWith([move(food, eating, 1000)]), [
        paid(food, 14500, daily: true),
      ]);
      expect(progressOf(review, food).status, PlanStatus.over);
    });

    test('ignore moves to bills, other months and the same budget', () {
      final plan = planWith([
        move(food, rent, 500),
        move(food, eating, 300, month: YearMonth(2026, 11)),
        move(food, food, 100),
      ]);
      expect(plan.moved, isEmpty);
      expect(plan.moves, isEmpty);
    });
  });

  group('parts and archives', () {
    const eating = 8;
    const uber = 9;
    final all = [
      ...categories,
      const PlanCategory(
        id: eating,
        type: CategoryType.expense,
        isDailySpending: true,
      ),
      const PlanCategory(
        id: uber,
        type: CategoryType.expense,
        isDailySpending: true,
      ),
    ];
    MonthPlan planWith({
      List<BudgetPart> parts = const [],
      List<BudgetArchive> archives = const [],
      List<BudgetMove> moves = const [],
      List<int> rollovers = const [],
    }) => MonthPlan.build(
      month: october,
      recurring: [...recurring, monthly(7, eating, 2000)],
      items: const [],
      categories: all,
      moves: moves,
      parts: parts,
      archives: archives,
      rollovers: rollovers,
    );
    BudgetPart part(int sub, int parent, int shillings, {YearMonth? to}) =>
        BudgetPart(
          categoryId: sub,
          parentId: parent,
          amountMinor: kes(shillings),
          fromMonth: YearMonth(2026, 9),
          toMonth: to,
        );

    test('parts split a day-to-day budget and never add to it', () {
      final before = planWith();
      final plan = planWith(
        parts: [
          part(uber, food, 3000),
          // Ended before October, of a bill, of itself: none count.
          part(uber, food, 100, to: YearMonth(2026, 9)),
          part(uber, rent, 100),
          part(food, food, 100),
        ],
      );
      expect(plan.partsOf(food).single.amountMinor, kes(3000));
      expect(plan.parts, hasLength(1));
      expect(plan.dayToDayBudgetMinor, before.dayToDayBudgetMinor);
      expect(plan.plannedOutgoingMinor, before.plannedOutgoingMinor);
    });

    test('an archived budget plans nothing from its month, and loses its '
        'moves and parts; a bill is never archived', () {
      final before = planWith();
      final plan = planWith(
        archives: [
          BudgetArchive(categoryId: eating, fromMonth: YearMonth(2026, 10)),
          BudgetArchive(categoryId: rent, fromMonth: YearMonth(2026, 10)),
          BudgetArchive(categoryId: food, fromMonth: YearMonth(2026, 11)),
        ],
        moves: [
          BudgetMove(
            month: october,
            fromCategoryId: food,
            toCategoryId: eating,
            amountMinor: kes(100),
          ),
        ],
        parts: [part(uber, eating, 500)],
      );
      expect(plan.lines.where((l) => l.categoryId == eating), isEmpty);
      expect(plan.lines.where((l) => l.categoryId == rent), isNotEmpty);
      expect(plan.lines.where((l) => l.categoryId == food), isNotEmpty);
      expect(plan.dayToDayBudgetMinor, before.dayToDayBudgetMinor - kes(2000));
      expect([for (final a in plan.archives) a.categoryId], [eating]);
      expect(plan.moved, isEmpty);
      expect(plan.parts, isEmpty);
    });

    test('only open day-to-day budgets roll over, and it adds to no plan', () {
      final before = planWith();
      final plan = planWith(
        rollovers: [food, eating, rent],
        archives: [
          BudgetArchive(categoryId: eating, fromMonth: YearMonth(2026, 10)),
        ],
      );
      expect(plan.rollovers, {food});
      expect(plan.rollsOver(food), isTrue);
      expect(
        planWith(rollovers: [food]).dayToDayBudgetMinor,
        before.dayToDayBudgetMinor,
      );
      expect(
        planWith(rollovers: [food]).plannedOutgoingMinor,
        before.plannedOutgoingMinor,
      );
    });

    test('a subcategory spends only what was spent in it', () {
      final spent = subcategorySpending(october, [
        entry(
          at: eat(2026, 10, 3),
          amount: kes(700),
          categoryId: food,
          subcategoryId: uber,
          categoryType: CategoryType.expense,
          isDailySpending: true,
        ),
        paid(food, 900, daily: true),
        entry(
          at: eat(2026, 11, 3),
          amount: kes(50),
          categoryId: food,
          subcategoryId: uber,
          categoryType: CategoryType.expense,
          isDailySpending: true,
        ),
      ]);
      expect(spent, {uber: kes(700)});
    });
  });
}
