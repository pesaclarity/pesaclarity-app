// Audit D16: a repayment of a loan the records never saw borrowed took
// Borrowed, a liability, below zero: money owed to the person that does
// not exist. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/journal.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

import '../../helpers/fuliza_audit.dart' as h;

void main() {
  test('D16 Borrowed in the journal never goes debit for a loan owed from '
      'before the records', () {
    // A bank loan of 100,000 taken before the records; one repayment
    // message of 10,000 (kind loanRepayment).
    final r = LedgerEntry(
      id: 1,
      accountId: 1,
      occurredAt: h.eat(2026, 10, 5),
      amountMinor: h.kes(10000),
      direction: TransactionDirection.outflow,
      kind: TransactionKind.loanRepayment,
      balanceAfterMinor: h.kes(5000),
    );
    final j = h.journal([r]);
    final borrowed = -h.posted(j, BookAccount.borrowed); // credit positive
    expect(
      borrowed,
      greaterThanOrEqualTo(0),
      reason:
          'a liability with a debit balance is an asset that does not '
          'exist (no opening for Borrowed; register says 90,000 owed)',
    );
  });

  final bank = AccountOpening(
    id: 2,
    type: AccountType.bank,
    openingBalanceMinor: 0,
    openingDate: h.eat(2026, 10, 1, 0),
  );
  const categories = {12: (key: 'loan_received', type: CategoryType.debt)};

  LedgerEntry loan(int id, DateTime at, int amount, {int accountId = 1}) =>
      LedgerEntry(
        id: id,
        accountId: accountId,
        occurredAt: at,
        amountMinor: amount,
        direction: TransactionDirection.inflow,
        kind: TransactionKind.bank,
        categoryId: 12,
        categoryType: CategoryType.debt,
      );

  LedgerEntry repay(int id, DateTime at, int amount) => LedgerEntry(
    id: id,
    accountId: 1,
    occurredAt: at,
    amountMinor: amount,
    direction: TransactionDirection.outflow,
    kind: TransactionKind.loanRepayment,
  );

  List<JournalEntry> post(List<LedgerEntry> history) => postJournal(
    accounts: [h.mpesa, bank],
    history: history,
    categories: categories,
  );

  Iterable<JournalEntry> before(List<JournalEntry> j) =>
      j.where((e) => e.source == JournalSource.borrowedBefore);

  test('owed from before the records is an opening, when the books start', () {
    final j = post([repay(1, h.eat(2026, 10, 5), h.kes(10000))]);
    final opening = before(j).single;
    expect(opening.at, h.mpesa.openingDate);
    expect(opening.memo, 'borrowed-before/KES');
    expect(opening.isBalanced, isTrue);
    expect(h.posted(j, BookAccount.borrowed), 0);
    expect(h.posted(j, BookAccount.openingBalances), h.kes(10000));
  });

  test('a loan in the records, partly repaid, needs no opening', () {
    final j = post([
      loan(1, h.eat(2026, 10, 2), h.kes(20000)),
      repay(2, h.eat(2026, 10, 5), h.kes(5000)),
    ]);
    expect(before(j), isEmpty);
    expect(-h.posted(j, BookAccount.borrowed), h.kes(15000));
  });

  test('a loan into the bank repaid from M-Pesa needs no opening', () {
    final j = post([
      loan(1, h.eat(2026, 10, 2), h.kes(20000), accountId: 2),
      repay(2, h.eat(2026, 10, 5), h.kes(5000)),
    ]);
    expect(before(j), isEmpty);
    expect(-h.posted(j, BookAccount.borrowed), h.kes(15000));
  });

  test('Borrowed is never below zero at any date', () {
    // 8,000 repaid before a loan of 20,000 came in, then 5,000 more.
    final j = post([
      repay(1, h.eat(2026, 10, 5), h.kes(8000)),
      loan(2, h.eat(2026, 10, 10), h.kes(20000)),
      repay(3, h.eat(2026, 10, 20), h.kes(5000)),
    ]);
    expect(
      before(j).single.lines,
      contains(
        isA<JournalLine>()
            .having((l) => l.account, 'account', BookAccount.borrowed)
            .having((l) => l.amountMinor, 'amount', -h.kes(8000)),
      ),
    );
    for (final day in [5, 6, 10, 11, 20, 21]) {
      expect(
        -h.posted(j, BookAccount.borrowed, to: h.eat(2026, 10, day, 23)),
        greaterThanOrEqualTo(0),
        reason: 'on 2026-10-$day',
      );
    }
    expect(-h.posted(j, BookAccount.borrowed), h.kes(15000));
  });

  test('posting only some accounts leaves it to the stored journal', () {
    final j = postJournal(
      accounts: [h.mpesa],
      history: [repay(1, h.eat(2026, 10, 5), h.kes(10000))],
      categories: categories,
      borrowedBefore: false,
    );
    expect(before(j), isEmpty);
  });
}
