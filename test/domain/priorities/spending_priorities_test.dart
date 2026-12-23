// Spending priorities (10-spending-priorities.md): precedence, future-only
// rules, and the reconciliation of 18 §16: the lines add up to total
// expenditure, with no double counting. Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/insights/insights_summary.dart';
import 'package:pesaclarity/src/domain/priorities/spending_priorities.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

void main() {
  final october = YearMonth(2026, 10);

  PriorityRule rule(
    PriorityTarget t,
    int id,
    SpendingPriority p, {
    DateTime? from,
  }) => PriorityRule(target: t, targetId: id, priority: p, effectiveFrom: from);

  test('transaction beats payee beats subcategory beats category', () {
    final e = entry(
      at: eat(2026, 10, 12),
      amount: kes(1200),
      payeeId: 7,
      categoryId: 1,
      categoryType: CategoryType.expense,
    );
    var rules = PriorityRules([
      rule(PriorityTarget.category, 1, SpendingPriority.basic),
    ]);
    expect(rules.of(e), SpendingPriority.basic);
    rules = PriorityRules([
      rule(PriorityTarget.category, 1, SpendingPriority.basic),
      rule(PriorityTarget.payee, 7, SpendingPriority.secondary),
    ]);
    expect(rules.of(e), SpendingPriority.secondary);
    rules = PriorityRules([
      rule(PriorityTarget.category, 1, SpendingPriority.basic),
      rule(PriorityTarget.payee, 7, SpendingPriority.secondary),
      rule(PriorityTarget.transaction, e.id, SpendingPriority.luxury),
    ]);
    expect(rules.of(e), SpendingPriority.luxury);
    expect(PriorityRules(const []).of(e), isNull);
  });

  test('a rule from today leaves earlier spending unclassified', () {
    final e = entry(
      at: eat(2026, 10, 1),
      amount: kes(500),
      categoryId: 1,
      categoryType: CategoryType.expense,
    );
    final rules = PriorityRules([
      rule(
        PriorityTarget.category,
        1,
        SpendingPriority.luxury,
        from: eat(2026, 10, 2),
      ),
    ]);
    expect(rules.of(e), isNull);
  });

  test('the lines add up to Insights expenditure, costs counted once', () {
    final history = [
      entry(
        at: eat(2026, 10, 5),
        amount: kes(25000),
        categoryId: 1,
        categoryType: CategoryType.expense,
        fee: kes(70),
      ),
      entry(
        at: eat(2026, 10, 6),
        amount: kes(4500),
        payeeId: 9,
        categoryId: 2,
        categoryType: CategoryType.expense,
        fee: kes(30),
      ),
      entry(
        at: eat(2026, 10, 7),
        amount: kes(1800),
        categoryId: 3,
        categoryType: CategoryType.expense,
      ),
      entry(
        at: eat(2026, 10, 30),
        amount: kes(400),
        kind: TransactionKind.charge,
      ),
      inflow(
        at: eat(2026, 9, 30),
        amount: kes(2000),
        kind: TransactionKind.fulizaDraw,
      ),
      entry(
        at: eat(2026, 10, 2),
        amount: kes(2300),
        kind: TransactionKind.fulizaRepayment,
        // A full repayment's message says nothing is left.
        owedAfter: 0,
      ),
      inflow(
        at: eat(2026, 10, 20),
        amount: kes(1000),
        kind: TransactionKind.reversal,
      ),
    ];
    final b = PriorityBreakdown.of(
      history,
      rules: PriorityRules([
        rule(PriorityTarget.category, 1, SpendingPriority.basic),
        rule(PriorityTarget.payee, 9, SpendingPriority.luxury),
      ]),
      from: october.startInstant,
      to: october.endInstant,
    );
    final insights = InsightsSummary.of(history, month: october).current;
    expect(b.totalMinor, insights.spendingMinor);
    expect(b.byPriority[SpendingPriority.basic], kes(25000));
    expect(b.byPriority[SpendingPriority.luxury], kes(4500));
    // 1,800 unclassified, less the 1,000 refund.
    expect(b.unclassifiedMinor, kes(800));
    // 70 + 30 fees and the 400 charge. The 300 the repayment paid beyond
    // the draw is not booked as a Fuliza charge: no verified price list
    // backs one, so it stays unexplained (audit D2, D8).
    // Encoded the defect (D2, D8): this counted 40 of Fuliza fees (540)
    // from an unsourced 1% a day.
    expect(b.financialCostsMinor, kes(500));
    expect(b.financialCostsMinor, insights.leakage.costsMinor);
  });
}
