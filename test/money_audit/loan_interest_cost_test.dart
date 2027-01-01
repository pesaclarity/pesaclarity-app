// HX-35 (owner, 1 Jan 2027): loan interest is a financial cost, never
// ordinary spending, whether it was filed under Loan interest or is the
// interest part of a loan repayment, and it counts exactly once. It stays
// in money out and in the books' expenses; it never comes off what is
// owed; it is leakage only when the person files it under a leakage
// category. Synthetic records.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/insights/leakage.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';

import '../domain/fixtures.dart';

void main() {
  const food = 1;
  const interestCategory = 2;
  const loan = 3;
  final from = eat(2026, 12, 1, 0);
  final to = eat(2027, 1, 1, 0);

  LedgerEntry record(
    int id,
    int day,
    int shillings, {
    TransactionDirection direction = TransactionDirection.outflow,
    TransactionKind kind = TransactionKind.paybill,
    int? categoryId,
    CategoryType? categoryType,
    bool isLoanInterest = false,
    int? interestPart,
    bool inLeakageCategory = false,
  }) => LedgerEntry(
    id: id,
    accountId: 1,
    occurredAt: eat(2026, 12, day),
    amountMinor: kes(shillings),
    direction: direction,
    kind: kind,
    categoryId: categoryId,
    categoryType: categoryType,
    isLoanInterest: isLoanInterest,
    interestPartMinor: interestPart == null ? null : kes(interestPart),
    inLeakageCategory: inLeakageCategory,
  );

  List<LedgerEntry> month({bool interestIsLeakage = false}) => [
    // Ordinary spending.
    record(
      1,
      2,
      1000,
      kind: TransactionKind.till,
      categoryId: food,
      categoryType: CategoryType.expense,
    ),
    // Interest paid and filed under Loan interest.
    record(
      2,
      5,
      300,
      categoryId: interestCategory,
      categoryType: CategoryType.expense,
      isLoanInterest: true,
      inLeakageCategory: interestIsLeakage,
    ),
    // A loan repayment of 1,200, 150 of it interest.
    record(
      3,
      10,
      1200,
      kind: TransactionKind.loanRepayment,
      categoryId: loan,
      categoryType: CategoryType.debt,
      interestPart: 150,
    ),
    // Interest given back, under Loan interest.
    record(
      4,
      20,
      50,
      direction: TransactionDirection.inflow,
      categoryId: interestCategory,
      categoryType: CategoryType.expense,
      isLoanInterest: true,
    ),
  ];

  test('each way of recording interest has one role and counts once', () {
    final m = month();
    expect(m.map(roleOf), [
      LedgerRole.spending,
      LedgerRole.loanInterest,
      LedgerRole.debtRepayment,
      LedgerRole.loanInterest,
    ]);
    expect(m.map(spendingOf), [kes(1000), 0, 0, 0]);
    expect(m.map(loanInterestOf), [0, kes(300), kes(150), -kes(50)]);
  });

  test('totals: out of spending, into financial costs, the same money out, '
      'never off what is owed', () {
    final t = LedgerTotals.of(month(), from: from, to: to);
    expect(t.spendingMinor, kes(1000));
    expect(t.loanInterestMinor, kes(400));
    expect(t.feesMinor, kes(400));
    expect(t.spendingMinor + t.feesMinor, kes(1400), reason: 'money out');
    expect(t.debtRepaymentMinor, kes(1050), reason: 'principal only');
  });

  test('the journal reads the same as the records, and its books keep the '
      'interest as an expense', () {
    final history = month();
    final journal = JournalBalances.ofRecords(
      [
        AccountOpening(
          id: 1,
          type: AccountType.mpesa,
          openingBalanceMinor: kes(10000),
          openingDate: eat(2026, 11, 1, 0),
        ),
      ],
      history,
      categories: const {
        food: (key: 'food', type: CategoryType.expense),
        interestCategory: (key: 'loan_interest', type: CategoryType.expense),
        loan: (key: 'loan_repayment', type: CategoryType.debt),
      },
    );
    final posted = LedgerTotals.of(
      history,
      from: from,
      to: to,
      journal: journal,
    );
    expect(posted, LedgerTotals.of(history, from: from, to: to));
    expect(
      journal.balanceOf(
        const BookAccount.category(interestCategory, income: false),
        currency: 'KES',
      ),
      kes(400),
      reason: 'total expenses keep it',
    );
  });

  test('Insights lists it under financial costs, not as leakage unless the '
      'person files it under a leakage category', () {
    final costs = LeakageBreakdown.of(month(), from: from, to: to);
    expect(costs.loanInterestMinor, kes(400));
    expect(costs.costsMinor, kes(400));
    expect([
      for (final g in costs.costGroups) (g.label, g.amountMinor),
    ], contains(('Loan interest', kes(400))));
    expect(costs.confirmedMinor, 0);

    final deemed = LeakageBreakdown.of(
      month(interestIsLeakage: true),
      from: from,
      to: to,
    );
    expect(deemed.confirmedMinor, kes(300));
  });
}
