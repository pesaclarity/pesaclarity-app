// DB-26: On repeat, Your week and the dearest weekday read each payment's
// spending from its journal entry where it is posted, as every other
// spending figure does, and as the payment reads alone only where it is
// not. Synthetic data; figures by hand.
//
// November 2026, three till payments to GREEN BASKET (ids 1-3): 1,000,
// 1,200 and 800. Payment 3's journal entry posts 500 of spending and 300
// of fees (its message printed no fee, but the journal holds what its
// postings say). Posted spending: 1,000 + 1,200 + 500 = 2,700; as the
// records read alone it would be 3,000.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/insights/spending_patterns.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

LedgerEntry _paid(int id, DateTime at, int amount) => LedgerEntry(
  id: id,
  accountId: 1,
  occurredAt: at,
  amountMinor: amount,
  direction: TransactionDirection.outflow,
  kind: TransactionKind.till,
  payeeName: 'GREEN BASKET',
);

void main() {
  final entries = [
    _paid(1, eat(2026, 11, 3), kes(1000)),
    _paid(2, eat(2026, 11, 10), kes(1200)),
    _paid(3, eat(2026, 11, 17), kes(800)),
  ];
  const money = BookAccount.money(1);
  JournalEntry spent(LedgerEntry e, int spending, [int fees = 0]) =>
      JournalEntry(
        source: JournalSource.transaction,
        sourceId: e.id,
        at: e.occurredAt,
        currency: 'KES',
        accountId: 1,
        lines: [
          JournalLine(money, -(spending + fees)),
          JournalLine(BookAccount.uncategorisedSpending, spending),
          JournalLine(BookAccount.fees, fees),
        ],
      );
  final journal = JournalBalances([
    spent(entries[0], kes(1000)),
    spent(entries[1], kes(1200)),
    spent(entries[2], kes(500), kes(300)),
  ]);

  test('On repeat totals the posted spending', () {
    final repeat = onRepeat(
      entries,
      month: YearMonth(2026, 11),
      journal: journal,
    ).single;
    expect(repeat.name, 'GREEN BASKET');
    expect(repeat.count, 3);
    expect(repeat.totalMinor, kes(2700));
  });

  test('without a journal each payment reads alone', () {
    final repeat = onRepeat(entries, month: YearMonth(2026, 11)).single;
    expect(repeat.totalMinor, kes(3000));
  });

  test('Your week reads the posted spending', () {
    // Monday 23 November 2026: the week just gone is 16-22 November.
    final week = yourWeekOf(
      entries,
      today: CalendarDate(2026, 11, 23),
      weekStartsOn: DateTime.monday,
      journal: journal,
    )!;
    expect(week.spentMinor, kes(500));
    // The weeks before, with spending: 1,200 and 1,000.
    expect(week.usualMinor, kes(1100));
  });

  test('an entry the journal has not posted reads alone', () {
    final late = _paid(4, eat(2026, 11, 24), kes(900));
    final repeat = onRepeat(
      [...entries, late],
      month: YearMonth(2026, 11),
      journal: journal,
    ).single;
    expect(repeat.count, 4);
    expect(repeat.totalMinor, kes(3600));
  });
}
