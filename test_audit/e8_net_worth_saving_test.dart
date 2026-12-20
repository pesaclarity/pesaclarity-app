// E8: money paid into a savings product that is not tracked as an account
// (role saving) posts Dr Savings in the journal, an asset, yet NetWorth
// reads only money accounts, so saving lowers net worth like spending.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/goals/net_worth.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';

import '../test/domain/fixtures.dart';

void main() {
  test('saving 10,000 into an outside savings product leaves net worth '
      'unchanged', () {
    final mpesa = AccountOpening(
      id: 1,
      type: AccountType.mpesa,
      openingBalanceMinor: kes(50000),
      openingDate: eat(2026, 10, 1, 0),
      openingSource: BalanceSource.userSet,
    );
    final history = [
      entry(
        at: eat(2026, 11, 5),
        amount: kes(10000),
        kind: TransactionKind.paybill,
        categoryId: 10,
        categoryType: CategoryType.savings,
        inPersonalSpace: true,
      ),
    ];
    final journal = JournalBalances.ofRecords(
      [mpesa],
      history,
      categories: {10: (key: 'savings', type: CategoryType.savings)},
    );
    expect(journal.balanceOf(BookAccount.savings, currency: 'KES'), kes(10000));
    final nw = NetWorth.at(
      now: eat(2026, 11, 20),
      accounts: [mpesa],
      balances: journal,
      debtsOwedMinor: 0,
      debtsRepaidThisMonthMinor: 0,
      debtsTakenThisMonthMinor: 0,
      lentOutstandingMinor: 0,
      lentOutstandingAtMonthStartMinor: 0,
    );
    expect(
      (nw.valueMinor, nw.changeThisMonthMinor),
      (kes(50000), 0),
      reason:
          'net worth ${nw.valueMinor / 100}, change this month '
          '${nw.changeThisMonthMinor / 100}',
    );
  });

  test('PF-04: a bank loan received but not registered under Debts does not '
      'raise net worth', () {
    final mpesa = AccountOpening(
      id: 1,
      type: AccountType.mpesa,
      openingBalanceMinor: kes(50000),
      openingDate: eat(2026, 10, 1, 0),
      openingSource: BalanceSource.userSet,
    );
    final history = [
      inflow(
        at: eat(2026, 11, 5),
        amount: kes(15000),
        kind: TransactionKind.bank,
        categoryId: 12,
        categoryType: CategoryType.debt,
        inPersonalSpace: true,
      ),
    ];
    final journal = JournalBalances.ofRecords(
      [mpesa],
      history,
      categories: {12: (key: 'loan_received', type: CategoryType.debt)},
    );
    expect(
      journal.balanceOf(BookAccount.borrowed, currency: 'KES'),
      kes(15000),
    );
    final nw = NetWorth.at(
      now: eat(2026, 11, 20),
      accounts: [mpesa],
      balances: journal,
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
}
