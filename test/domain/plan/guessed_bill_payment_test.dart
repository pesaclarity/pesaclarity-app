import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/forecast/cash_flow_forecast.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

/// Audit SB-6: a payment whose category was only guessed never pays a bill
/// on its own. Expected values are worked out by hand.
void main() {
  const rent = 1;
  const food = 2;
  const categories = [
    PlanCategory(id: rent, type: CategoryType.expense),
    PlanCategory(id: food, type: CategoryType.expense, isDailySpending: true),
  ];
  final december = YearMonth(2026, 12);
  final plan = MonthPlan.build(
    month: december,
    recurring: [
      RecurringBill(
        id: 1,
        name: 'Rent',
        categoryId: rent,
        amountMinor: kes(32000),
        frequency: RecurrenceFrequency.monthly,
        startDate: CalendarDate(2026, 1, 28),
      ),
      RecurringBill(
        id: 2,
        name: 'Food',
        categoryId: food,
        amountMinor: kes(15000),
        frequency: RecurrenceFrequency.monthly,
        startDate: CalendarDate(2026, 1, 1),
      ),
    ],
    items: const [],
    categories: categories,
  );

  // A KES 32,000 send on 10 December that the categoriser guessed as Rent.
  LedgerEntry send(
    int category,
    int shillings, {
    required bool guessed,
    bool daily = false,
  }) => LedgerEntry(
    id: category * 10 + (guessed ? 1 : 0),
    accountId: 1,
    occurredAt: eat(2026, 12, 10),
    amountMinor: kes(shillings),
    direction: TransactionDirection.outflow,
    kind: TransactionKind.sent,
    categoryId: category,
    categoryType: CategoryType.expense,
    isDailySpending: daily,
    categoryIsAuto: guessed,
  );
  final guessedRent = send(rent, 32000, guessed: true);

  test('a 32,000 send guessed as Rent leaves Rent 32,000 owed', () {
    final review = MonthReview.of(plan, [guessedRent]);
    final r = review.categories.singleWhere((c) => c.categoryId == rent);
    final line = r.lines.single;
    expect(line.paidMinor, 0);
    expect(line.unpaidMinor, kes(32000));
    expect(line.isPaid, isFalse);
    // The guess is offered against the bill, for the person to confirm.
    expect(line.guessedMinor, kes(32000));
    // It was still spent.
    expect(r.actualMinor, kes(32000));
    expect(r.status, isNot(PlanStatus.done));
  });

  test('the same send, confirmed as Rent, pays it', () {
    final review = MonthReview.of(plan, [send(rent, 32000, guessed: false)]);
    final line = review.categories
        .singleWhere((c) => c.categoryId == rent)
        .lines
        .single;
    expect(line.isPaid, isTrue);
    expect(line.guessedMinor, 0);
  });

  test('Rent stays set aside in the flows still to come', () {
    final flows = scheduledFlows(plan, [
      guessedRent,
    ], today: CalendarDate(2026, 12, 14));
    expect(flows.single.name, 'Rent');
    expect(flows.single.amountMinor, kes(32000));
    expect(flows.single.date, CalendarDate(2026, 12, 28));
  });

  test('guessed day-to-day spending still counts against its budget', () {
    final review = MonthReview.of(plan, [
      send(food, 4000, guessed: true, daily: true),
    ]);
    final f = review.categories.singleWhere((c) => c.categoryId == food);
    expect(f.actualMinor, kes(4000));
    expect(f.lines.single.paidMinor, kes(4000));
    expect(f.lines.single.guessedMinor, 0);
  });
}
