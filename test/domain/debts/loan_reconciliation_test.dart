// Audit N02: reconcile a loan against a lender's statement balance.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/debts/loan_reconciliation.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

void main() {
  final opened = CalendarDate(2026, 1, 10);
  final statement = CalendarDate(2026, 6, 30);
  final repayments = [
    ReconciledRepayment(
      date: CalendarDate(2026, 2, 10),
      amountMinor: kes(10000),
    ),
    ReconciledRepayment(
      date: CalendarDate(2026, 3, 10),
      amountMinor: kes(10000),
      interestPartMinor: kes(1500),
    ),
    // After the statement: not counted.
    ReconciledRepayment(
      date: CalendarDate(2026, 7, 10),
      amountMinor: kes(10000),
    ),
  ];

  LoanReconciliation reconcile(int lender) => LoanReconciliation(
    openingMinor: kes(100000),
    openingDate: opened,
    lenderBalanceMinor: lender,
    statementDate: statement,
    repayments: repayments,
  );

  test('shows the gap when the lender says more is owed', () {
    final r = reconcile(kes(86000));
    // 100,000 - 10,000 - 8,500 principal.
    expect(r.appBalanceMinor, kes(81500));
    expect(r.repaymentsCounted, 2);
    expect(r.recordedInterestMinor, kes(1500));
    expect(r.gapMinor, kes(4500));
    expect(r.kind, LoanGapKind.lenderHigher);
  });

  test('one dated interest adjustment with a reason, repayments untouched', () {
    final r = reconcile(kes(86000));
    final before = [for (final p in repayments) p.principalMinor];
    final adjustment = r.adjustment(reason: ' Statement June 2026 ');
    expect(adjustment.amountMinor, kes(4500));
    expect(adjustment.date, statement);
    expect(adjustment.reason, 'Statement June 2026');
    expect([for (final p in repayments) p.principalMinor], before);
  });

  test('never an adjustment without a reason', () {
    expect(
      () => reconcile(kes(86000)).adjustment(reason: '  '),
      throwsArgumentError,
    );
  });

  test('a lower lender balance is never interest', () {
    final r = reconcile(kes(80000));
    expect(r.kind, LoanGapKind.lenderLower);
    expect(r.gapMinor, -kes(1500));
    expect(() => r.adjustment(reason: 'x'), throwsStateError);
  });

  test('matching balances need nothing', () {
    final r = reconcile(kes(81500));
    expect(r.kind, LoanGapKind.matched);
    expect(() => r.adjustment(reason: 'x'), throwsStateError);
  });

  test('an interest part above the amount counts as all interest', () {
    final p = ReconciledRepayment(
      date: CalendarDate(2026, 2, 1),
      amountMinor: 100,
      interestPartMinor: 500,
    );
    expect(p.principalMinor, 0);
  });

  test('refuses a statement before the opening date', () {
    expect(
      () => LoanReconciliation(
        openingMinor: 1,
        openingDate: statement,
        lenderBalanceMinor: 1,
        statementDate: opened,
        repayments: const [],
      ),
      throwsArgumentError,
    );
  });
}
