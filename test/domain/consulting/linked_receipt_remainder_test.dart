// DB-4: a receipt linked to a consulting invoice posts only what no
// allocation takes; the allocated part goes to Payments to match, which
// the invoice's own posting clears. Figures worked out by hand.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/consulting/billing/books_journal.dart';

const _bank = BookAccount.money(1);
const _sales = BookAccount.category(7, income: true);
const _supplies = BookAccount.category(8, income: false);

JournalEntry _entry(List<JournalLine> lines) => JournalEntry(
  source: JournalSource.transaction,
  sourceId: 1,
  at: DateTime.utc(2026, 11, 20),
  currency: 'KES',
  accountId: 1,
  lines: lines,
);

Map<BookAccount, int> _lines(JournalEntry e) => {
  for (final l in e.lines) l.account: l.amountMinor,
};

void main() {
  test('filed as Customer payments: the 100,000 comes off Owed to you, '
      'not counted again', () {
    final e = replaceLinkedIncome(
      _entry(const [
        JournalLine(_bank, 10000000),
        JournalLine(BookAccount.owedToYou, -10000000),
      ]),
      10000000,
    );
    expect(_lines(e), {_bank: 10000000, paymentsToMatch: -10000000});
    expect(e.isBalanced, isTrue);
  });

  test('a 100,000 sale receipt with 60,000 linked: 40,000 stays income', () {
    final e = replaceLinkedIncome(
      _entry(const [
        JournalLine(_bank, 10000000),
        JournalLine(_sales, -10000000),
      ]),
      6000000,
    );
    expect(_lines(e), {
      _bank: 10000000,
      _sales: -4000000,
      paymentsToMatch: -6000000,
    });
  });

  test('a refund of 10,000 out with a 100 fee: the fee stays a cost', () {
    final e = replaceLinkedIncome(
      _entry(const [
        JournalLine(_supplies, 1000000),
        JournalLine(BookAccount.fees, 10000),
        JournalLine(_bank, -1010000),
      ]),
      -1000000,
    );
    expect(_lines(e), {
      BookAccount.fees: 10000,
      _bank: -1010000,
      paymentsToMatch: 1000000,
    });
  });

  test('linked beyond what the entry holds: only the 100,000 it holds '
      'moves; the money side is never touched', () {
    final e = replaceLinkedIncome(
      _entry(const [
        JournalLine(_bank, 10000000),
        JournalLine(BookAccount.owedToYou, -10000000),
      ]),
      12000000,
    );
    expect(_lines(e), {_bank: 10000000, paymentsToMatch: -10000000});
  });
}
