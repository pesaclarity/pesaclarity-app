import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/plan/month_snapshot.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart';
import 'package:pesaclarity/src/domain/plan/surplus_split.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/plan/application/plan_providers.dart';

import '../../domain/fixtures.dart';

// Synthetic categories: 1 Groceries, 2 Begging, 3 Rent.
const _groceries = 1;
const _begging = 2;
const _rent = 3;

final _month = YearMonth(2026, 10);

const _categories = [
  PlanCategory(
    id: _groceries,
    type: CategoryType.expense,
    isDailySpending: true,
    key: 'groceries',
  ),
  PlanCategory(id: _begging, type: CategoryType.expense, key: 'begging'),
  PlanCategory(id: _rent, type: CategoryType.expense, key: 'rent'),
];

LedgerEntry _spent(int categoryId, int shillings, {LeakType? leak}) => entry(
  at: eat(2026, 10, 6),
  amount: kes(shillings),
  categoryId: categoryId,
  categoryType: CategoryType.expense,
  leakType: leak ?? LeakType.none,
);

final _spending = [
  _spent(_groceries, 4000),
  _spent(_begging, 500, leak: LeakType.begging),
];

PlanView _view(MonthPlan plan, {MonthSnapshot? snapshot}) => PlanView(
  review: MonthReview.of(plan, _spending),
  groups: const [],
  surplus: const SurplusSplit(
    surplusMinor: 0,
    toDebtMinor: 0,
    toSavingsMinor: 0,
  ),
  debtShareBasisPoints: 0,
  hasDebt: false,
  snapshot: snapshot,
);

MonthPlan _plan({List<RecurringBill> recurring = const []}) => MonthPlan.build(
  month: _month,
  recurring: recurring,
  items: const [],
  categories: _categories,
);

void main() {
  test('no plan rows before the person creates any, whatever was spent', () {
    final view = _view(_plan());
    expect(view.plan.lines, isEmpty);
    expect(view.categoryRows, isEmpty);
  });

  test('a plan the person made stays as it is; spending alone adds no row', () {
    final view = _view(
      _plan(
        recurring: [
          RecurringBill(
            id: 7,
            name: 'Rent',
            categoryId: _rent,
            amountMinor: kes(15000),
            frequency: RecurrenceFrequency.monthly,
            startDate: CalendarDate(2026, 1, 1),
          ),
        ],
      ),
    );
    final rows = view.categoryRows;
    expect(rows, hasLength(1));
    expect(rows.single.categoryId, _rent);
    expect(rows.single.plannedMinor, kes(15000));
    expect(rows.single.actualMinor, 0);
    expect(rows.map((r) => r.categoryId), isNot(contains(_begging)));
  });

  test('a closed month hides frozen rows nobody planned, keeps the rest', () {
    final snapshot = MonthSnapshot(
      month: _month,
      frozenAt: DateTime.utc(2026, 11, 2),
      categories: [
        CategorySnapshot(
          categoryId: _rent,
          plannedMinor: kes(15000),
          actualMinor: kes(15000),
        ),
        // Stored by month close for spending with no plan line.
        CategorySnapshot(
          categoryId: _begging,
          plannedMinor: 0,
          actualMinor: kes(500),
        ),
      ],
      carriedArrears: const [],
    );
    final rows = _view(_plan(), snapshot: snapshot).categoryRows;
    expect(rows.map((r) => r.categoryId), [_rent]);
    expect(rows.single.plannedMinor, kes(15000));
    // The stored snapshot itself is not changed.
    expect(snapshot.categories, hasLength(2));
  });
}
