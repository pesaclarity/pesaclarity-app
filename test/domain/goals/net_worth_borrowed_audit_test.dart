// PF-04: a loan received but not registered under Debts raised net worth,
// since NetWorth read only Debts while the journal held it as Borrowed.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/goals/net_worth.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

import '../fixtures.dart';

void main() {
  final mpesa = AccountOpening(
    id: 1,
    type: AccountType.mpesa,
    openingBalanceMinor: kes(50000),
    openingDate: eat(2026, 10, 1, 0),
    openingSource: BalanceSource.userSet,
  );
  const categories = {12: (key: 'loan_received', type: CategoryType.debt)};

  LedgerEntry loan({bool borrowedForDebt = false}) => inflow(
    at: eat(2026, 11, 5),
    amount: kes(15000),
    kind: TransactionKind.bank,
    categoryId: 12,
    categoryType: CategoryType.debt,
    inPersonalSpace: true,
    borrowedForDebt: borrowedForDebt,
  );

  LedgerEntry repayment(int amount, {bool repaysDebt = false}) => entry(
    at: eat(2026, 11, 10),
    amount: amount,
    kind: TransactionKind.loanRepayment,
    categoryId: 12,
    categoryType: CategoryType.debt,
    inPersonalSpace: true,
    repaysDebt: repaysDebt,
  );

  NetWorth worth(
    List<LedgerEntry> history, {
    int owed = 0,
    int repaid = 0,
    int taken = 0,
  }) => NetWorth.at(
    now: eat(2026, 11, 20),
    accounts: [mpesa],
    balances: JournalBalances.ofRecords(
      [mpesa],
      history,
      categories: categories,
    ),
    entries: history,
    debtsOwedMinor: owed,
    debtsRepaidThisMonthMinor: repaid,
    debtsTakenThisMonthMinor: taken,
    lentOutstandingMinor: 0,
    lentOutstandingAtMonthStartMinor: 0,
  );

  test('PF-04: a bank loan received but not registered under Debts does not '
      'raise net worth', () {
    final history = [loan()];
    final journal = JournalBalances.ofRecords(
      [mpesa],
      history,
      categories: categories,
    );
    expect(
      journal.balanceOf(BookAccount.borrowed, currency: 'KES'),
      kes(15000),
    );
    final nw = NetWorth.at(
      now: eat(2026, 11, 20),
      accounts: [mpesa],
      balances: journal,
      entries: history,
      debtsOwedMinor: 0, // nothing registered under Debts
      debtsRepaidThisMonthMinor: 0,
      debtsTakenThisMonthMinor: 0,
      lentOutstandingMinor: 0,
      lentOutstandingAtMonthStartMinor: 0,
    );
    expect(
      nw.valueMinor,
      kes(50000),
      reason:
          'net worth ${nw.valueMinor / 100} although the journal holds '
          '15,000 Borrowed',
    );
  });

  test('the unregistered loan is shown apart and is no change this month', () {
    final nw = worth([loan()], taken: kes(15000));
    expect(nw.outsideDebtsMinor, kes(15000));
    expect(nw.startOfMonthMinor, kes(50000));
    expect(nw.changeThisMonthMinor, 0);
  });

  test('a loan entered in Debts by hand, not linked, counts once', () {
    final nw = worth([loan()], owed: kes(15000), taken: kes(15000));
    expect(nw.valueMinor, kes(50000));
    expect(nw.outsideDebtsMinor, 0);
    expect(nw.changeThisMonthMinor, 0);
  });

  test('repaying that debt through a linked repayment counts once', () {
    final nw = worth(
      [loan(), repayment(kes(5000), repaysDebt: true)],
      owed: kes(10000),
      repaid: kes(5000),
      taken: kes(15000),
    );
    expect(nw.debtsMinor, kes(10000));
    expect(nw.valueMinor, kes(50000));
  });

  test('a family loan filed as borrowed for a debt counts once', () {
    final nw = worth(
      [loan(borrowedForDebt: true)],
      owed: kes(15000),
      taken: kes(15000),
    );
    expect(nw.debtsMinor, kes(15000));
    expect(nw.outsideDebtsMinor, 0);
  });

  test('repaying a loan from before the records owes nothing back', () {
    final history = [repayment(kes(10000))];
    expect(borrowedOutsideDebts([mpesa], history), 0);
    final nw = worth(history);
    expect(nw.debtsMinor, 0);
    expect(nw.valueMinor, kes(40000));
  });

  test('the unregistered loan comes down as it is repaid, in date order', () {
    final early = entry(
      at: eat(2026, 10, 20),
      amount: kes(4000),
      kind: TransactionKind.loanRepayment,
      categoryId: 12,
      categoryType: CategoryType.debt,
    );
    // The October repayment, before the loan, takes nothing off it.
    expect(
      borrowedOutsideDebts([mpesa], [early, loan(), repayment(kes(5000))]),
      kes(10000),
    );
    expect(
      borrowedOutsideDebts(
        [mpesa],
        [loan(), repayment(kes(5000))],
        at: eat(2026, 11, 6),
      ),
      kes(15000),
    );
  });
}
