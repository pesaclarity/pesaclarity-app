// Audit B5: what a transaction posted, read by the date of each entry.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';

import '../fixtures.dart';

void main() {
  const bank = BookAccount.money(1);
  const food = BookAccount.uncategorisedSpending;

  JournalEntry spent(DateTime at, int minor) => JournalEntry(
    source: JournalSource.transaction,
    sourceId: 7,
    at: at,
    currency: 'KES',
    lines: [JournalLine(food, minor), JournalLine(bank, -minor)],
  );

  final payment = entry(id: 7, at: eat(2026, 10, 10), amount: kes(3000));
  final october = (from: eat(2026, 10, 1, 0), to: eat(2026, 11, 1, 0));
  final december = (from: eat(2026, 12, 1, 0), to: eat(2027, 1, 1, 0));

  test('one date: everything in its period, nothing elsewhere', () {
    final j = JournalBalances([spent(eat(2026, 10, 10), kes(3000))]);
    expect(j.isPostedApart(payment), isFalse);
    expect(
      j.partsIn(payment, from: october.from, to: october.to)!.spendingMinor,
      kes(3000),
    );
    expect(
      j.partsIn(payment, from: december.from, to: december.to)!.spendingMinor,
      0,
    );
  });

  test('an edit posted forward: the closed month keeps what it posted', () {
    final j = JournalBalances([
      spent(eat(2026, 10, 10), kes(2500)),
      // Posted again on the same day before the month closed.
      spent(eat(2026, 10, 10), -kes(2500)),
      spent(eat(2026, 10, 10), kes(2500)),
      // Then reversed and posted again in December.
      spent(eat(2026, 12, 14), -kes(2500)),
      spent(eat(2026, 12, 14), kes(3000)),
    ]);
    expect(j.isPostedApart(payment), isTrue);
    expect(j.partsOf(payment)!.spendingMinor, kes(3000));
    expect(
      j.partsIn(payment, from: october.from, to: october.to)!.spendingMinor,
      kes(2500),
    );
    expect(
      j.partsIn(payment, from: december.from, to: december.to)!.spendingMinor,
      kes(500),
    );
  });

  test('a payment posted forward on one date counts where it posted', () {
    final j = JournalBalances([spent(eat(2026, 12, 14), kes(3000))]);
    expect(j.isPostedApart(payment), isTrue);
    expect(
      j.partsIn(payment, from: october.from, to: october.to)!.spendingMinor,
      0,
    );
    expect(
      j.partsIn(payment, from: december.from, to: december.to)!.spendingMinor,
      kes(3000),
    );
  });
}
