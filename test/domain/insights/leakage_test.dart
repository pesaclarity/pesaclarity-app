import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/health/health_inputs.dart';
import 'package:pesaclarity/src/domain/insights/insights_summary.dart';
import 'package:pesaclarity/src/domain/insights/leakage.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

final october = YearMonth(2026, 10);
final september = YearMonth(2026, 9);

LedgerEntry leak(LeakType type, int shillings, DateTime at, {int fee = 0}) =>
    entry(
      at: at,
      amount: kes(shillings),
      leakType: type,
      payeeId: 9,
      categoryType: CategoryType.expense,
      fee: fee,
    );

final history = [
  // Salary.
  inflow(
    at: eat(2026, 10, 25),
    amount: kes(100000),
    categoryType: CategoryType.income,
  ),
  inflow(
    at: eat(2026, 9, 25),
    amount: kes(100000),
    categoryType: CategoryType.income,
  ),
  leak(LeakType.lifestyle, 12000, eat(2026, 10, 3), fee: kes(30)),
  leak(LeakType.lifestyle, 4200, eat(2026, 10, 17)),
  leak(LeakType.friends, 7400, eat(2026, 10, 9)),
  leak(LeakType.family, 5300, eat(2026, 10, 12)),
  leak(LeakType.fees, 200, eat(2026, 10, 12)),
  // Ordinary spending is not a leak, but its transaction cost is.
  entry(
    at: eat(2026, 10, 5),
    amount: kes(25000),
    categoryType: CategoryType.expense,
    fee: kes(70),
  ),
  // A bank charge.
  entry(at: eat(2026, 10, 30), amount: kes(400), kind: TransactionKind.charge),
  // A Fuliza draw on 30 September repaid in October, 300 more than drawn.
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
  // A refund from a lifestyle payee does not reduce leakage.
  inflow(
    at: eat(2026, 10, 20),
    amount: kes(1000),
    kind: TransactionKind.reversal,
  ),
  // September leakage.
  leak(LeakType.lifestyle, 10900, eat(2026, 9, 10)),
];

LeakageAssessment assess(
  int id,
  LeakageState state,
  int amount, {
  LeakageComponent component = LeakageComponent.whole,
  int? part,
  int? recognised,
  DateTime? at,
  String currency = 'KES',
}) => LeakageAssessment(
  transactionId: id,
  component: component,
  partPosition: part,
  amountMinor: amount,
  recognisedMinor: recognised,
  state: state,
  occurredAt: at ?? eat(2026, 10, 3),
  currency: currency,
);

void main() {
  // Approved metric change D-L (12-leakage-rules.md): ordinary fees and
  // whole leak-type payee amounts are no longer leakage.
  test('reports financial costs apart and splits Fuliza fees out', () {
    final b = LeakageBreakdown.of(
      history,
      from: october.startInstant,
      to: october.endInstant,
    );
    // Transaction costs 30 + 70 and the 400 charge; the "fees" payee's
    // whole 200 payment is spending, not a cost.
    expect(b.feesMinor, kes(30 + 70 + 400));
    // Encoded the defect (D2, D8): 40 of the 300 the repayment paid beyond
    // the 2,000 drawn counted as daily charges by an unverified 1%-a-day
    // rule. Owner decision (23 Dec 2026, D2/D8): under Safaricom's tariff
    // 2,000 owed is 24.00 a day; 1 and 2 Oct explain 48, and 252 stays
    // unexplained.
    expect(b.fulizaMinor, kes(48));
    expect(b.costsMinor, kes(548));
    expect(b.costGroups.map((g) => g.label), ['Fees', 'Fuliza fees']);
  });

  test('a payee leak type or an ordinary fee is not leakage', () {
    final b = LeakageBreakdown.of(
      history,
      from: october.startInstant,
      to: october.endInstant,
    );
    expect(b.totalMinor, 0);
    expect(b.potentialMinor, 0);
    expect(b.groups.map((g) => g.label), ['Confirmed', 'Potential']);
  });

  test('counts confirmed leakage only, potential apart, dismissed never', () {
    final b = LeakageBreakdown.of(
      history,
      from: october.startInstant,
      to: october.endInstant,
      assessments: [
        assess(1, LeakageState.confirmed, kes(200)),
        assess(2, LeakageState.potential, kes(300)),
        assess(3, LeakageState.dismissed, kes(900)),
      ],
    );
    expect(b.confirmedMinor, kes(200));
    expect(b.totalMinor, kes(200));
    expect(b.potentialMinor, kes(300));
    expect(b.dismissedCount, 1);
  });

  test('a partial component counts only its amount, capped and once', () {
    final b = LeakageBreakdown.of(
      const [],
      from: october.startInstant,
      to: october.endInstant,
      assessments: [
        // A 200 late fee inside a 3,200 payment.
        assess(
          7,
          LeakageState.confirmed,
          kes(200),
          component: LeakageComponent.part,
          part: 1,
          recognised: kes(200),
        ),
        // The same component again is not counted twice.
        assess(
          7,
          LeakageState.confirmed,
          kes(200),
          component: LeakageComponent.part,
          part: 1,
        ),
        // A refund lowered the recognised fee to 10.
        assess(
          8,
          LeakageState.confirmed,
          kes(30),
          component: LeakageComponent.fee,
          recognised: kes(10),
        ),
        // Other currency and outside the period are left out.
        assess(9, LeakageState.confirmed, 500, currency: 'USD'),
        assess(10, LeakageState.confirmed, 500, at: eat(2026, 11, 1)),
      ],
    );
    expect(b.totalMinor, kes(210));
  });

  test('matches the leakage the Financial Health Index scores', () {
    final plan = MonthPlan.build(
      month: october,
      recurring: const [],
      items: const [],
      categories: const [],
    );
    final assessments = [assess(1, LeakageState.confirmed, kes(200))];
    final inputs = HealthInputs.forMonth(
      plan: plan,
      history: history,
      leakageAssessments: assessments,
    );
    final b = LeakageBreakdown.of(
      history,
      from: october.startInstant,
      to: october.endInstant,
      assessments: assessments,
    );
    expect(b.totalMinor, inputs.leakageMinor);
    expect(inputs.leakageMinor, kes(200));
  });

  test('costs never exceed spending with fees (no double counting)', () {
    final summary = InsightsSummary.of(history, month: october);
    expect(
      summary.current.leakage.costsMinor,
      lessThanOrEqualTo(summary.current.spendingMinor),
    );
  });

  test('percentLabel rounds half up', () {
    expect(percentLabel(1749), '17%');
    expect(percentLabel(1750), '18%');
    expect(shareBasisPoints(kes(30100), kes(177000)), 1700);
    expect(shareBasisPoints(1, 0), isNull);
  });

  group('InsightsSummary', () {
    final summary = InsightsSummary.of(history, month: october);

    test('covers six months, oldest first', () {
      expect(summary.trend.map((m) => m.month.month), [5, 6, 7, 8, 9, 10]);
      expect(summary.current.month, october);
      expect(summary.previous!.month, september);
      expect(summary.hasData, isTrue);
    });

    test('has no leakage without assessments', () {
      expect(summary.current.leakageMinor, 0);
      expect(summary.previous!.leakageMinor, 0);
      expect(summary.leakageChangeMinor, 0);
      expect(summary.halfLeakageMinor, 0);
    });

    test('counts spending with fees per month', () {
      // 16,200 + 7,400 + 5,300 + 200 + 25,000 spending, less the 1,000
      // refund, plus 500 in fees (100 transaction costs and the 400
      // charge). Encoded the defect (D2, D8): this added 40 of Fuliza
      // fees from an unverified rule (see above). Owner decision (23 Dec
      // 2026, D2/D8): the 48 Safaricom's tariff explains is added.
      expect(summary.current.spendingMinor, kes(53648));
      expect(summary.previous!.spendingMinor, kes(10900));
      expect(summary.trend.first.spendingMinor, 0);
    });

    test('has no data with no entries', () {
      expect(InsightsSummary.of(const [], month: october).hasData, isFalse);
    });
  });

  test('begging spending is not leakage until assessed', () {
    final breakdown = LeakageBreakdown.of(
      [leak(LeakType.begging, 500, eat(2026, 10, 6))],
      from: october.startInstant,
      to: october.endInstant,
    );
    expect(breakdown.totalMinor, 0);
  });

  group('Begging category (owner, 2026-12-16)', () {
    LedgerEntry begged(int id, int shillings) => entry(
      id: id,
      at: eat(2026, 10, 6),
      amount: kes(shillings),
      categoryType: CategoryType.expense,
      inLeakageCategory: true,
    );
    LeakageAssessment assessed(int id, LeakageState state, int shillings) =>
        LeakageAssessment(
          transactionId: id,
          component: LeakageComponent.whole,
          amountMinor: kes(shillings),
          state: state,
          occurredAt: eat(2026, 10, 6),
          currency: 'KES',
        );

    test('spending in Begging is confirmed leakage with its reason', () {
      final b = LeakageBreakdown.of(
        [begged(501, 500), begged(502, 300)],
        from: october.startInstant,
        to: october.endInstant,
      );
      expect(b.confirmedMinor, kes(800));
      expect(b.confirmedByCategoryMinor, kes(800));
      expect(beggingCategoryRule, 'Begging category');
    });

    test('a dismissal takes one transaction out', () {
      final b = LeakageBreakdown.of(
        [begged(511, 500), begged(512, 300)],
        from: october.startInstant,
        to: october.endInstant,
        assessments: [assessed(511, LeakageState.dismissed, 500)],
      );
      expect(b.confirmedMinor, kes(300));
      expect(b.dismissedCount, 1);
    });

    test('an assessment of the whole counts once, not twice', () {
      final b = LeakageBreakdown.of(
        [begged(521, 500)],
        from: october.startInstant,
        to: october.endInstant,
        assessments: [assessed(521, LeakageState.confirmed, 200)],
      );
      expect(b.confirmedMinor, kes(200));
      expect(b.confirmedByCategoryMinor, 0);
    });
  });
}
