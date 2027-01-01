// Characterisation tests for docs/audit/intelligence/08-accounting-dependencies.md.
// They pin today's behaviour (brief §7) so the design claims are proved,
// not asserted. No production code is changed by this file.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/budget/budget_alerts.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/insights/leakage.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';

final _at = DateTime.utc(2026, 11, 10, 9);
var _id = 1;

LedgerEntry _e({
  required int amount,
  TransactionDirection direction = TransactionDirection.outflow,
  TransactionKind kind = TransactionKind.paybill,
  CategoryType? type,
  int fee = 0,
  int? transferPairId,
  int? interestPart,
  LeakType leakType = LeakType.none,
  bool personal = true,
  int? payeeId = 7,
}) => LedgerEntry(
  id: _id++,
  accountId: 1,
  occurredAt: _at,
  amountMinor: amount,
  direction: direction,
  kind: kind,
  feeMinor: fee,
  payeeId: payeeId,
  categoryId: type == null ? null : 40,
  categoryType: type,
  transferPairId: transferPairId,
  interestPartMinor: interestPart,
  leakType: leakType,
  inPersonalSpace: personal,
);

void main() {
  group('INV-1 role reads category type, never its name', () {
    test('LedgerEntry carries no category name, so a name cannot steer '
        'roleOf; the type the person picked does', () {
      // Same money, same category id 40. Only the stored type differs.
      final asExpense = _e(amount: 500000, type: CategoryType.expense);
      final asSavings = _e(amount: 500000, type: CategoryType.savings);
      expect(roleOf(asExpense), LedgerRole.spending);
      expect(roleOf(asSavings), LedgerRole.saving);
      expect(spendingOf(asSavings), 0);
    });
  });

  group('INV-2 asset movements are not spending', () {
    test('own transfer pair: no spending, no ledger out', () {
      final out = _e(amount: 1000000, transferPairId: 99);
      expect(roleOf(out), LedgerRole.ownTransfer);
      expect(spendingOf(out), 0);
      expect(ledgerOutOf(out), 0);
    });

    test('uncategorised agent withdrawal is an own transfer', () {
      final w = _e(
        amount: 300000,
        kind: TransactionKind.withdrawal,
        fee: 2900,
        payeeId: null,
      );
      expect(roleOf(w), LedgerRole.ownTransfer);
      expect(spendingOf(w), 0);
    });

    test('savings contribution (savings type, money out) is saving', () {
      final s = _e(amount: 200000, type: CategoryType.savings);
      expect(roleOf(s), LedgerRole.saving);
      expect(spendingOf(s), 0);
    });

    test('savings withdrawal (savings type, money in) comes out of savings, '
        'not income (E6)', () {
      final s = _e(
        amount: 200000,
        direction: TransactionDirection.inflow,
        kind: TransactionKind.received,
        type: CategoryType.savings,
      );
      expect(roleOf(s), LedgerRole.saving);
      expect(incomeOf(s), 0);
    });
  });

  group('INV-3 borrowing and repayment', () {
    test(
      'loan disbursement (debt type, money in) is borrowing, not income',
      () {
        final loan = _e(
          amount: 5000000,
          direction: TransactionDirection.inflow,
          kind: TransactionKind.bank,
          type: CategoryType.debt,
        );
        expect(roleOf(loan), LedgerRole.borrowing);
        expect(incomeOf(loan), 0);
        expect(moneyInOf(loan), 0);
      },
    );

    test('Fuliza draw is borrowing', () {
      final draw = _e(
        amount: 50000,
        direction: TransactionDirection.inflow,
        kind: TransactionKind.fulizaDraw,
      );
      expect(roleOf(draw), LedgerRole.borrowing);
      expect(incomeOf(draw), 0);
    });

    // HX-35 (owner, 1 Jan 2027): loan interest is a financial cost, never
    // ordinary spending. Was: the interest part is spending.
    test('loan repayment: only the interest part is a financial cost', () {
      final r = _e(
        amount: 1200000,
        kind: TransactionKind.loanRepayment,
        type: CategoryType.debt,
        interestPart: 150000,
      );
      expect(roleOf(r), LedgerRole.debtRepayment);
      expect(spendingOf(r), 0);
      expect(loanInterestOf(r), 150000);
    });

    test('loan repayment with no interest part reads as all principal', () {
      final r = _e(amount: 1200000, type: CategoryType.debt);
      expect(spendingOf(r), 0);
    });
  });

  group('INV-4 fees and refunds', () {
    test('a transaction fee stays out of spending and is counted as a fee', () {
      final pay = _e(amount: 320000, type: CategoryType.expense, fee: 5300);
      expect(spendingOf(pay), 320000);
      expect(feeOf(pay), 5300);
      expect(ledgerOutOf(pay), 325300);
    });

    test('a stand-alone charge message is a fee', () {
      final c = _e(amount: 3000, kind: TransactionKind.charge);
      expect(roleOf(c), LedgerRole.fee);
    });

    test('money back under an expense category lowers spending', () {
      final refund = _e(
        amount: 120000,
        direction: TransactionDirection.inflow,
        kind: TransactionKind.received,
        type: CategoryType.expense,
      );
      expect(roleOf(refund), LedgerRole.reversal);
      expect(spendingOf(refund), -120000);
    });
  });

  group('leakage model after D-L (brief §10–§11)', () {
    test('an ordinary fee is a financial cost, not leakage (G-LK-1)', () {
      final rent = _e(amount: 2500000, type: CategoryType.expense, fee: 10800);
      final b = LeakageBreakdown.of(
        [rent],
        from: _at.subtract(const Duration(days: 1)),
        to: _at.add(const Duration(days: 1)),
      );
      expect(b.feesMinor, 10800);
      expect(b.costsMinor, 10800);
      expect(b.totalMinor, 0);
    });

    test('a payee leak type no longer makes the whole amount leakage '
        '(G-LK-2)', () {
      final dinner = _e(
        amount: 450000,
        type: CategoryType.expense,
        leakType: LeakType.lifestyle,
      );
      final b = LeakageBreakdown.of(
        [dinner],
        from: _at.subtract(const Duration(days: 1)),
        to: _at.add(const Duration(days: 1)),
      );
      expect(b.totalMinor, 0);
      expect(b.potentialMinor, 0);
    });

    test('leakage never exceeds spending plus fees for one entry', () {
      final e = _e(
        amount: 300000,
        type: CategoryType.expense,
        fee: 2300,
        leakType: LeakType.lifestyle,
      );
      final b = LeakageBreakdown.of(
        [e],
        from: _at.subtract(const Duration(days: 1)),
        to: _at.add(const Duration(days: 1)),
      );
      expect(b.totalMinor, lessThanOrEqualTo(spendingOf(e) + feeOf(e)));
    });
  });

  group('BUD budget variance today (doc 13)', () {
    BudgetAlert alert(int planned, int used) => BudgetAlert(
      categoryId: 1,
      name: 'Food',
      plannedMinor: planned,
      usedMinor: used,
      daysLeft: 10,
      level: BudgetAlertLevel.over,
    );

    test('KES 10,000 budget, KES 14,000 spent: 140%, KES 4,000 over', () {
      final a = alert(1000000, 1400000);
      expect(a.usedPercent, 140);
      expect(a.overMinor, 400000);
    });

    test('exactly on budget is not over', () {
      const p = CategoryProgress(
        categoryId: 1,
        plannedMinor: 1000000,
        actualMinor: 1000000,
        lines: [],
      );
      expect(p.status, isNot(PlanStatus.over));
      expect(p.leftMinor, 0);
    });

    test('zero budget with spending: share undefined, over by the amount '
        '(B-3 fixed)', () {
      final a = alert(0, 50000);
      expect(a.usedPercent, isNull);
      expect(a.overMinor, 50000);
    });

    test('unplanned spending is always over', () {
      const p = CategoryProgress(
        categoryId: null,
        plannedMinor: 0,
        actualMinor: 1,
        lines: [],
      );
      expect(p.status, PlanStatus.over);
    });
  });
}
