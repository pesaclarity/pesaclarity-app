// Audit N01: inferred money in must not silently start a payday cycle.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/plan/payday.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

const salary = 1;
const gift = 2;
const rent = 3;

final november = YearMonth(2026, 11);

MonthPlan plan() => MonthPlan.build(
  month: november,
  recurring: [
    RecurringBill(
      id: 1,
      name: 'Salary',
      categoryId: salary,
      amountMinor: kes(100000),
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 1, 25),
    ),
    RecurringBill(
      id: 2,
      name: 'Rent',
      categoryId: rent,
      amountMinor: kes(25000),
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 1, 5),
    ),
  ],
  items: const [],
  categories: const [
    PlanCategory(id: salary, type: CategoryType.income, key: 'salary'),
    PlanCategory(id: gift, type: CategoryType.income, key: 'gifts'),
    PlanCategory(id: rent, type: CategoryType.expense, key: 'rent'),
  ],
);

void main() {
  test('an unfiled bank inflow (e.g. a loan) is only a candidate', () {
    // A loan a bank paid into Personal, not filed: reads just like pay.
    final loanLike = inflow(
      at: eat(2026, 11, 18),
      amount: kes(60000),
      kind: TransactionKind.bank,
      inPersonalSpace: true,
    );
    final payday = detectPayday(
      plan: plan(),
      entries: [loanLike],
      today: CalendarDate(2026, 11, 19),
    );
    expect(payday, isNotNull);
    expect(payday!.basis, PaydayBasis.candidate);
    expect(payday.needsConfirmation, isTrue);
    expect(payday.fromMessage, isFalse);
    expect(payday.candidates, [loanLike]);
  });

  test('income in an unplanned category matched by amount is a candidate', () {
    final payday = detectPayday(
      plan: plan(),
      entries: [
        inflow(
          at: eat(2026, 11, 18),
          amount: kes(55000),
          categoryId: gift,
          categoryType: CategoryType.income,
          payeeId: 4,
        ),
      ],
      today: CalendarDate(2026, 11, 19),
    );
    expect(payday?.basis, PaydayBasis.candidate);
  });

  test('confirmed salary is not inflated by a candidate', () {
    final payday = detectPayday(
      plan: plan(),
      entries: [
        inflow(
          at: eat(2026, 11, 24),
          amount: kes(98000),
          categoryId: salary,
          categoryType: CategoryType.income,
          payeeId: 1,
        ),
        inflow(
          at: eat(2026, 11, 22),
          amount: kes(70000),
          kind: TransactionKind.bank,
        ),
      ],
      today: CalendarDate(2026, 11, 26),
    );
    expect(payday!.basis, PaydayBasis.confirmed);
    expect(payday.needsConfirmation, isFalse);
    expect(payday.amountMinor, kes(98000));
    expect(payday.date, CalendarDate(2026, 11, 24));
    expect(payday.candidates, hasLength(1));
  });

  test('a candidate on the planned date still needs confirmation', () {
    final payday = detectPayday(
      plan: plan(),
      entries: [
        inflow(
          at: eat(2026, 11, 24),
          amount: kes(60000),
          kind: TransactionKind.bank,
        ),
      ],
      today: CalendarDate(2026, 11, 26),
    );
    expect(payday!.basis, PaydayBasis.candidate);
    expect(payday.needsConfirmation, isTrue);
    expect(payday.amountMinor, kes(60000));
  });

  test('the planned date alone is a planned payday', () {
    final payday = detectPayday(
      plan: plan(),
      entries: const [],
      today: CalendarDate(2026, 11, 26),
    );
    expect(payday!.basis, PaydayBasis.planned);
    expect(payday.needsConfirmation, isFalse);
    expect(payday.amountMinor, kes(100000));
  });
}
