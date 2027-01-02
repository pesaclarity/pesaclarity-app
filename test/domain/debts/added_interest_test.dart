// D-40: a repayment's interest part first clears interest the lender added
// to that loan, oldest first, up to the repayment's date; the rest is a new
// cost. Synthetic figures.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/debts/added_interest.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';

import '../fixtures.dart';

void main() {
  AddedInterest added(int id, int debt, int day, int shillings) =>
      AddedInterest(
        id: id,
        debtId: debt,
        at: eat(2026, 11, day, 0),
        currency: 'KES',
        amountMinor: kes(shillings),
      );
  InterestPayment paid(int tx, int debt, int day, int shillings) =>
      InterestPayment(
        transactionId: tx,
        debtId: debt,
        at: eat(2026, 11, day, 10),
        currency: 'KES',
        interestMinor: kes(shillings),
      );

  test('oldest added interest first, only on its own loan and date', () {
    final cleared = clearAddedInterest(
      added: [added(2, 1, 10, 300), added(1, 1, 5, 1000), added(3, 2, 5, 50)],
      payments: [
        // Before any interest was added: clears nothing.
        paid(20, 1, 4, 400),
        paid(21, 1, 12, 1200),
        paid(22, 1, 20, 500),
      ],
    );
    expect(cleared, [
      AddedInterestCleared(
        adjustmentId: 1,
        transactionId: 21,
        debtId: 1,
        at: eat(2026, 11, 12, 10),
        currency: 'KES',
        amountMinor: kes(1000),
      ),
      AddedInterestCleared(
        adjustmentId: 2,
        transactionId: 21,
        debtId: 1,
        at: eat(2026, 11, 12, 10),
        currency: 'KES',
        amountMinor: kes(200),
      ),
      AddedInterestCleared(
        adjustmentId: 2,
        transactionId: 22,
        debtId: 1,
        at: eat(2026, 11, 20, 10),
        currency: 'KES',
        amountMinor: kes(100),
      ),
    ]);
    expect(clearedByTransaction(cleared), {21: kes(1200), 22: kes(100)});
    expect(
      capitalisedInterestOutstanding(
        added: [added(2, 1, 10, 300), added(1, 1, 5, 1000), added(3, 2, 5, 50)],
        cleared: cleared,
      ),
      {1: 0, 2: kes(50)},
    );
  });

  test('the same records in any order clear the same', () {
    final a = [added(1, 1, 5, 1000), added(2, 1, 5, 500)];
    final p = [paid(7, 1, 5, 600), paid(6, 1, 5, 600)];
    final one = clearAddedInterest(added: a, payments: p);
    final two = clearAddedInterest(added: a.reversed, payments: p.reversed);
    expect(one, two);
    expect(clearedByTransaction(one), {6: kes(600), 7: kes(600)});
  });

  test('a repayment read by its parts: cleared interest is paid, not a '
      'cost; the rest of the interest is', () {
    final repayment = LedgerEntry(
      id: 9,
      accountId: 1,
      occurredAt: eat(2026, 12, 10),
      amountMinor: kes(15000),
      direction: TransactionDirection.outflow,
      kind: TransactionKind.loanRepayment,
      categoryType: CategoryType.debt,
      repaysDebt: true,
      interestPartMinor: kes(12000),
    );
    final parts = repayment.asLoanParts(
      interest: interestOf(repayment),
      interestCategoryId: 4,
      cleared: kes(10000),
    );
    expect(parts.map((p) => p.amountMinor), [kes(13000), kes(2000)]);
    expect(parts.map(loanInterestOf), [0, kes(2000)]);
    expect(parts.map(clearedInterestOf), [kes(10000), 0]);
    final t = LedgerTotals.of(
      parts,
      from: eat(2026, 12, 1, 0),
      to: eat(2027, 1, 1, 0),
    );
    expect(t.loanInterestMinor, kes(2000));
    expect(t.capitalisedInterestPaidMinor, kes(10000));
    expect(t.interestPaidMinor, kes(12000));
    expect(t.debtRepaymentMinor, kes(3000));
    expect(t.moneyOutMinor, kes(12000));
    // Nothing cleared: the parts are as they always were.
    expect(
      repayment
          .asLoanParts(interest: kes(12000), interestCategoryId: 4)
          .map((p) => (p.amountMinor, p.interestPartMinor)),
      [(kes(3000), null), (kes(12000), kes(12000))],
    );
  });
}
