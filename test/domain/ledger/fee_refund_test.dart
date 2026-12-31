// HX-36: a charge given back (a charge coming in) took off spending, so a
// month's fees stayed as charged and spending fell by money never spent.
// It now takes off fees, in the totals read from entries and in the books.
// Synthetic data only.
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

  group('a charge given back', () {
    final history = [
      entry(
        at: eat(2026, 11, 3),
        amount: kes(1000),
        categoryId: 2,
        categoryType: CategoryType.expense,
      ),
      // The bank charges 50, then gives it back.
      entry(
        at: eat(2026, 11, 4),
        amount: kes(50),
        kind: TransactionKind.charge,
      ),
      inflow(
        at: eat(2026, 11, 6),
        amount: kes(50),
        kind: TransactionKind.charge,
      ),
    ];

    test('is a fee refund, not a refund of spending', () {
      expect(roleOf(history[2]), LedgerRole.feeRefund);
      expect(spendingOf(history[2]), 0);
    });

    test('takes off fees in the totals', () {
      final totals = totalsOf(history);
      expect(totals.feesMinor, 0);
      expect(totals.spendingMinor, kes(1000));
    });

    test('takes off fees in the books', () {
      final books = Books.of(
        history,
        accounts: accounts,
        categories: categories,
      );
      expect(flowOf(books, BookAccount.fees), 0);
      expect(
        flowOf(books, const BookAccount.category(2, income: false)),
        kes(1000),
      );
      expect(flowOf(books, BookAccount.uncategorisedSpending), 0);
    });
  });
}
