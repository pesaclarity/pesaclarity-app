// DB-26, DB-27 (L1-7): Insights' money in reads the journal where a
// transaction is posted, keeping Home's definition: money that arrived.
// Home (LedgerTotals), the chart, the category breakdown, the month looked
// back on and the findings all read it through one rule (arrivedOf), so
// they agree for the same scope and period. Synthetic data; figures by
// hand.
//
// December 2026, one business bank account:
// - 10 Dec: KES 10,000 from a customer under Sales (id 1). The journal
//   posted 6,000 off what the customer owed (Owed to you) and 4,000 as
//   income: 10,000 arrived, 4,000 of it income.
// - 12 Dec: KES 5,000 under Sales linked to an invoice (id 2): the journal
//   replaced its income with Payments to match. 5,000 arrived, no income.
// - 14 Dec: KES 2,000 from someone not named yet (id 3): arrived, waiting
//   in Not yet sorted.
// Money in: 10,000 + 5,000 + 2,000 = 17,000. Income: 4,000.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/insights/category_breakdown.dart';
import 'package:pesaclarity/src/domain/insights/findings.dart';
import 'package:pesaclarity/src/domain/insights/month_look_back.dart';
import 'package:pesaclarity/src/domain/insights/spending_charts.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

const _sales = 40;
const _stall = 41;

void main() {
  final entries = [
    inflow(
      id: 1,
      at: eat(2026, 12, 10, 9),
      amount: kes(10000),
      kind: TransactionKind.bank,
      categoryId: _sales,
      categoryType: CategoryType.income,
    ),
    inflow(
      id: 2,
      at: eat(2026, 12, 12, 9),
      amount: kes(5000),
      kind: TransactionKind.bank,
      categoryId: _sales,
      categoryType: CategoryType.income,
    ),
    inflow(id: 3, at: eat(2026, 12, 14, 9), amount: kes(2000)),
  ];
  const money = BookAccount.money(1);
  JournalEntry posted(int id, DateTime at, List<JournalLine> lines) =>
      JournalEntry(
        source: JournalSource.transaction,
        sourceId: id,
        at: at,
        currency: 'KES',
        accountId: 1,
        lines: lines,
      );
  final journal = JournalBalances([
    posted(1, entries[0].occurredAt, [
      JournalLine(money, kes(10000)),
      JournalLine(BookAccount.owedToYou, -kes(6000)),
      JournalLine(const BookAccount.category(_sales, income: true), -kes(4000)),
    ]),
    posted(2, entries[1].occurredAt, [
      JournalLine(money, kes(5000)),
      const JournalLine(
        BookAccount.fixed(BookAccountKind.paymentsToMatch),
        -500000,
      ),
    ]),
    posted(3, entries[2].occurredAt, [
      JournalLine(money, kes(2000)),
      JournalLine(BookAccount.notYetSorted, -kes(2000)),
    ]),
  ]);
  final december = ChartWindow(
    CalendarDate(2026, 12, 1),
    CalendarDate(2027, 1, 1),
  );
  final november = ChartWindow(CalendarDate(2026, 11, 1), december.start);
  final today = CalendarDate(2026, 12, 20);

  test('arrivedOf reads the posted income and what settled money owed', () {
    expect(arrivedOf(entries[0], journal.partsOf(entries[0])), kes(10000));
    expect(arrivedOf(entries[1], journal.partsOf(entries[1])), kes(5000));
    expect(arrivedOf(entries[2], journal.partsOf(entries[2])), kes(2000));
  });

  test('Home money in is 17,000 and income 4,000', () {
    final totals = LedgerTotals.of(
      entries,
      from: december.start.startInstant,
      to: december.end.startInstant,
      journal: journal,
    );
    expect(totals.moneyInMinor, kes(17000));
    expect(totals.incomeMinor, kes(4000));
  });

  test('the chart, breakdown, look back and findings show the same 17,000', () {
    final chart = SpendingChart.forWindow(
      entries,
      window: december,
      previous: november,
      today: today,
      moneyIn: true,
      journal: journal,
    );
    expect(chart.totalMinor, kes(17000));
    expect(
      {for (final s in chart.slices) s.key: s.amountMinor},
      {
        const CategorySlice(_sales): kes(15000),
        const UncategorisedSlice(): kes(2000),
      },
    );
    final breakdown = CategoryBreakdown.of(
      entries,
      categoryId: _sales,
      window: december,
      previous: november,
      moneyIn: true,
      journal: journal,
    );
    expect(breakdown.totalMinor, kes(15000));
    final lookBack = MonthLookBack.of(
      entries,
      month: YearMonth(2026, 12),
      today: today,
      moneyIn: true,
      journal: journal,
    );
    expect(lookBack.inMinor, kes(17000));
    final income = findingsFor(
      entries,
      today: today,
      moneyIn: true,
      journal: journal,
    ).whereType<IncomeFinding>().single;
    expect(income.nowMinor, kes(17000));
  });

  test('a subcategory of money in opens its own row, not spending', () {
    final stall = entry(
      id: 4,
      at: eat(2026, 12, 15, 9),
      amount: kes(7000),
      direction: TransactionDirection.inflow,
      kind: TransactionKind.bank,
      categoryId: _sales,
      subcategoryId: _stall,
      categoryType: CategoryType.income,
    );
    final breakdown = CategoryBreakdown.of(
      [stall],
      categoryId: _sales,
      window: december,
      previous: november,
      moneyIn: true,
    );
    expect(breakdown.rows.single.subcategoryId, _stall);
    expect(breakdown.totalMinor, kes(7000));
    final spent = CategoryBreakdown.of(
      [stall],
      categoryId: _sales,
      window: december,
      previous: november,
    );
    expect(spent.totalMinor, 0, reason: 'money in is never spending');
  });
}
