// HX-38, HX-39: Business Home put the books' accrual totals beside rows
// summed from raw entries, and read "Owed to you" from the lending
// register. BusinessMonth reads every row from the books' profit and loss,
// so revenue less cost of sales and expenses is the profit exactly, and
// cash received and Owed to you come from the books too. Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/business_month.dart';
import 'package:pesaclarity/src/domain/books/business_report.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  const sales = BookAccount.category(1, income: true);
  const rent = BookAccount.category(2, income: false);
  const transport = BookAccount.category(3, income: false);
  const mpesa = BookAccount.money(10);
  var id = 0;
  JournalEntry entry(DateTime at, List<JournalLine> lines) => JournalEntry(
    source: JournalSource.transaction,
    sourceId: ++id,
    at: at,
    currency: 'KES',
    lines: lines,
  );
  final books = Books.of(
    const [],
    accounts: const [],
    categories: const {},
    journal: [
      // A cash sale of 10,000 whose stock cost 6,000.
      entry(DateTime.utc(2026, 11, 3, 9), const [
        JournalLine(mpesa, 1000000),
        JournalLine(sales, -1000000),
      ]),
      entry(DateTime.utc(2026, 11, 3, 9), const [
        JournalLine(BookAccount.costOfSales, 600000),
        JournalLine(BookAccount.stock, -600000),
      ]),
      // An invoice for 8,000 not paid yet, and one of 5,000 paid later.
      entry(DateTime.utc(2026, 11, 5, 9), const [
        JournalLine(BookAccount.owedToYou, 800000),
        JournalLine(sales, -800000),
      ]),
      entry(DateTime.utc(2026, 11, 6, 9), const [
        JournalLine(BookAccount.owedToYou, 500000),
        JournalLine(sales, -500000),
      ]),
      entry(DateTime.utc(2026, 11, 9, 9), const [
        JournalLine(mpesa, 500000),
        JournalLine(BookAccount.owedToYou, -500000),
      ]),
      // The owner puts in 20,000: money in, never money received.
      entry(DateTime.utc(2026, 11, 10, 9), const [
        JournalLine(mpesa, 2000000),
        JournalLine(BookAccount.ownerCapital, -2000000),
      ]),
      // Costs.
      entry(DateTime.utc(2026, 11, 12, 9), const [
        JournalLine(rent, 300000),
        JournalLine(mpesa, -300000),
      ]),
      entry(DateTime.utc(2026, 11, 13, 9), const [
        JournalLine(transport, 50000),
        JournalLine(BookAccount.fees, 1500),
        JournalLine(mpesa, -51500),
      ]),
    ],
  );
  final period = ReportPeriod.thisMonth(CalendarDate(2026, 11, 20));
  final pnl = profitAndLoss(
    books,
    period,
    categoryNames: const {1: 'Sales', 2: 'Rent', 3: 'Transport'},
    currency: 'KES',
  );

  test('revenue, cost of sales, expenses and profit add up to the books', () {
    final month = BusinessMonth.of(
      pnl,
      cashReceivedMinor: 0,
      owedToYouMinor: 0,
    );
    expect(month.revenueMinor, 2300000);
    expect(month.costOfSalesMinor, 600000);
    expect(month.expensesMinor, 351500);
    expect(month.topExpenses, ['Rent', 'Transport', 'Fees and charges']);
    expect(
      month.revenueMinor - month.costOfSalesMinor - month.expensesMinor,
      month.profitMinor,
    );
    expect(month.profitMinor, pnl.profitMinor);
  });

  test('cash received is money from customers, not money put in', () {
    expect(
      cashReceived(
        books,
        from: period.from.startInstant,
        to: period.to.startInstant,
        currency: 'KES',
      ),
      // The cash sale and the invoice paid; not the owner's 20,000.
      1500000,
    );
  });

  test('Owed to you is the books\' receivable', () {
    expect(
      books.balanceOf(
        BookAccount.owedToYou,
        currency: 'KES',
        to: period.to.startInstant,
      ),
      800000,
    );
  });
}
