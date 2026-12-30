// Phase 1, Batch D (S3; audits SB-6b, SB-6c, SB-9): a bill is paid by what
// is placed on it. Water 1,000 (due the 5th) and Electricity 3,000 (due
// the 20th) share Utilities. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/plan/bill_placements.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart';
import 'package:pesaclarity/src/domain/plan/plan_payment.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

const utilities = 1;
const rent = 2;
const water = 10;
const electricity = 11;
const rentBill = 12;

final december = YearMonth(2026, 12);
final november = YearMonth(2026, 11);

RecurringBill bill(int id, String name, int category, int shillings, int day) =>
    RecurringBill(
      id: id,
      name: name,
      categoryId: category,
      amountMinor: kes(shillings),
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 1, day),
    );

MonthPlan planFor(YearMonth month) => MonthPlan.build(
  month: month,
  recurring: [
    bill(water, 'Water', utilities, 1000, 5),
    bill(electricity, 'Electricity', utilities, 3000, 20),
    bill(rentBill, 'Rent', rent, 20000, 1),
  ],
  items: const [],
  categories: const [
    PlanCategory(id: utilities, type: CategoryType.expense),
    PlanCategory(id: rent, type: CategoryType.expense),
  ],
);

BillRef waterDec() => BillRef.recurring(water, CalendarDate(2026, 12, 5));
BillRef powerDec() =>
    BillRef.recurring(electricity, CalendarDate(2026, 12, 20));

Map<String, (int paid, bool isPaid)> lines(MonthReview r) => {
  for (final c in r.categories)
    for (final l in c.lines) l.line.name: (l.paidMinor, l.isPaid),
};

void main() {
  final kplc = entry(
    id: 1,
    at: eat(2026, 12, 18),
    amount: kes(3000),
    categoryId: utilities,
  );

  test('SB-6b: 3,000 placed on Electricity pays Electricity, not Water', () {
    final r = MonthReview.of(
      planFor(december),
      [kplc],
      placements: BillPlacements(
        byEntry: {
          1: {powerDec(): kes(3000)},
        },
      ),
    );
    expect(lines(r)['Electricity'], (kes(3000), true));
    expect(lines(r)['Water'], (0, false));
    expect(
      r.categories.singleWhere((c) => c.categoryId == utilities).actualMinor,
      kes(3000),
    );
  });

  test('two bills owing and not placed: neither is paid, it waits to be '
      'placed', () {
    final r = MonthReview.of(planFor(december), [kplc]);
    expect(lines(r)['Electricity'], (0, false));
    expect(lines(r)['Water'], (0, false));
    final u = r.categories.singleWhere((c) => c.categoryId == utilities);
    expect(u.toPlaceMinor, kes(3000));
    expect(u.actualMinor, kes(3000));
  });

  test('enough for every bill owing pays them all without asking', () {
    final r = MonthReview.of(planFor(december), [
      entry(
        id: 2,
        at: eat(2026, 12, 3),
        amount: kes(4000),
        categoryId: utilities,
      ),
    ]);
    expect(lines(r)['Water'], (kes(1000), true));
    expect(lines(r)['Electricity'], (kes(3000), true));
  });

  test('one bill in its category is paid as before', () {
    final r = MonthReview.of(planFor(december), [
      entry(id: 3, at: eat(2026, 12, 1), amount: kes(15000), categoryId: rent),
    ]);
    expect(lines(r)['Rent'], (kes(15000), false));
  });

  test('one payment for two bills, split as placed', () {
    final r = MonthReview.of(
      planFor(december),
      [
        entry(
          id: 4,
          at: eat(2026, 12, 3),
          amount: kes(2500),
          categoryId: utilities,
        ),
      ],
      placements: BillPlacements(
        byEntry: {
          4: {waterDec(): kes(1000), powerDec(): kes(1500)},
        },
      ),
    );
    expect(lines(r)['Water'], (kes(1000), true));
    expect(lines(r)['Electricity'], (kes(1500), false));
  });

  test('two partial payments to one bill add up', () {
    final r = MonthReview.of(
      planFor(december),
      [
        entry(
          id: 5,
          at: eat(2026, 12, 6),
          amount: kes(1000),
          categoryId: utilities,
        ),
        entry(
          id: 6,
          at: eat(2026, 12, 19),
          amount: kes(2000),
          categoryId: utilities,
        ),
      ],
      placements: BillPlacements(
        byEntry: {
          5: {powerDec(): kes(1000)},
          6: {powerDec(): kes(2000)},
        },
      ),
    );
    expect(lines(r)['Electricity'], (kes(3000), true));
    expect(lines(r)['Water'], (0, false));
  });

  test('SB-9: Rent paid on 29 Nov, placed on December, pays December', () {
    final early = entry(
      id: 7,
      at: eat(2026, 11, 29),
      amount: kes(20000),
      categoryId: rent,
    );
    final placed = BillPlacements(
      byEntry: {
        7: {BillRef.recurring(rentBill, CalendarDate(2026, 12, 1)): kes(20000)},
      },
    );
    final dec = MonthReview.of(planFor(december), [early], placements: placed);
    expect(lines(dec)['Rent'], (kes(20000), true));
    // November keeps the spending, but it does not pay November's rent.
    final nov = MonthReview.of(planFor(november), [early], placements: placed);
    expect(lines(nov)['Rent'], (0, false));
    expect(
      nov.categories.singleWhere((c) => c.categoryId == rent).actualMinor,
      kes(20000),
    );
  });

  test('SB-6c: Electricity marked paid pays Electricity, not Water', () {
    final mark = MarkedPaidBill(
      categoryId: utilities,
      paidOn: CalendarDate(2026, 12, 18),
      amountMinor: 300000,
      bill: BillRef.recurring(electricity, CalendarDate(2026, 12, 20)),
    );
    final r = MonthReview.of(
      planFor(december),
      const [],
      markedPaidMinor: markedPaidTotals([mark]),
      placements: BillPlacements.none.withMarks([mark]),
    );
    expect(lines(r)['Electricity'], (kes(3000), true));
    expect(lines(r)['Water'], (0, false));
  });

  test('placing more than a bill owes pays it, and no other bill', () {
    final r = MonthReview.of(
      planFor(december),
      [
        entry(
          id: 8,
          at: eat(2026, 12, 3),
          amount: kes(1500),
          categoryId: utilities,
        ),
      ],
      placements: BillPlacements(
        byEntry: {
          8: {waterDec(): kes(1500)},
        },
      ),
    );
    expect(lines(r)['Water'], (kes(1000), true));
    expect(lines(r)['Electricity'], (0, false));
  });
}
