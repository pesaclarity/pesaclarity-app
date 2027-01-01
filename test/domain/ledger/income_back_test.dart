// HX-37: money out filed under an income category counted as spending.
// It now takes off income, in the totals read from entries and in the
// books. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

void main() {
  const categories = <int, BookCategory>{
    1: (key: 'salary', type: CategoryType.income),
    2: (key: 'food', type: CategoryType.expense),
  };
  final accounts = [
    AccountOpening(
      id: 1,
      type: AccountType.bank,
      openingBalanceMinor: kes(10000),
      openingDate: eat(2026, 10, 1, 0),
    ),
  ];
  final november = YearMonth(2026, 11);

  LedgerTotals totalsOf(List<LedgerEntry> history) => LedgerTotals.of(
    history,
    from: november.startInstant,
    to: november.endInstant,
  );

  int flowOf(Books books, BookAccount account) => books.balanceOf(
    account,
    currency: 'KES',
    from: november.startInstant,
    to: november.endInstant,
  );

  group('money out filed under an income category', () {
    final history = [
      inflow(
        at: eat(2026, 11, 2),
        amount: kes(30000),
        payeeId: 1,
        categoryId: 1,
        categoryType: CategoryType.income,
      ),
      // Paid back to the employer: overpaid salary returned.
      entry(
        at: eat(2026, 11, 5),
        amount: kes(2000),
        kind: TransactionKind.sent,
        categoryId: 1,
        categoryType: CategoryType.income,
      ),
    ];

    test('takes off income, and is not spending', () {
      expect(spendingOf(history[1]), 0);
      expect(incomeOf(history[1]), -kes(2000));
      final totals = totalsOf(history);
      expect(totals.incomeMinor, kes(28000));
      expect(totals.spendingMinor, 0);
    });

    test('takes off the income category in the books', () {
      final books = Books.of(
        history,
        accounts: accounts,
        categories: categories,
      );
      // In the account's normal direction: the month's income is 28,000.
      expect(
        flowOf(books, const BookAccount.category(1, income: true)),
        kes(28000),
      );
      expect(flowOf(books, const BookAccount.category(1, income: false)), 0);
      expect(flowOf(books, BookAccount.uncategorisedSpending), 0);
    });
  });
}
