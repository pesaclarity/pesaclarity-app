// L2 lineage: withholding tax (WHT) has two postings and three readers.
//   Consulting path: recordPayment -> invoice_payments(kind withheldTax) +
//     withheld_taxes(invoicePaymentId set) -> ConsultingJournal posts
//     Dr Withholding tax credit (asset) / Cr Owed to you.
//   Legacy invoice / sale path: TaxRepository.withhold -> withheld_taxes
//     (invoicePaymentId null) -> BooksAdjustmentsJournal posts
//     Dr Tax (EXPENSE) / Cr Owed to you.
//   Tax screen: taxFigures(...).withheldMinor counts only the legacy
//     JournalSource.withheld line on Tax; TaxView.withheld lists only
//     legacy rows (TaxRepository.withheld filters invoicePaymentId null).
// The same economic event (a client kept back 5%) must read the same.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/tax_repository.dart';
import 'package:pesaclarity/src/domain/books/adjustment_postings.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/business_report.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';
import 'package:pesaclarity/src/features/tax/application/tax_providers.dart';

import '../test/helpers/lin_biz_helpers.dart';

void main() {
  const whtCredit = BookAccount.fixed(BookAccountKind.withholdingTaxCredit);

  Future<(AppDatabase, int)> paidWithWht() async {
    final db = await businessDb();
    final invoice = await issueKesInvoice(db);
    await ConsultingBillingRepository(db).recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 9500000,
      withheldMinor: 500000,
    );
    return (db, invoice);
  }

  test('control: Books hold the consulting WHT as a tax credit', () async {
    final (db, _) = await paidWithWht();
    final books = await linContainer(db).read(booksProvider.future);
    expect(books.balanceOf(whtCredit, currency: 'KES'), 500000);
  });

  test('Tax: consulting WHT counts against income tax still to pay', () async {
    final (db, _) = await paidWithWht();
    final books = await linContainer(db).read(booksProvider.future);
    final f = taxFigures(
      books,
      from: CalendarDate(2026, 1, 1).startInstant,
      to: linToday.addDays(1).startInstant,
      currency: 'KES',
    );
    // Control: the fee income is the same as the Books (accrual).
    expect(f.incomeMinor, 10000000);
    // IncomeTaxEstimate.leftMinor = tax - withheldMinor - paidToKra.
    expect(
      f.withheldMinor,
      500000,
      reason: 'KES 5,000 withheld by the client is tax already paid',
    );
  });

  test('Tax: the year\'s withheld list includes consulting WHT', () async {
    final (db, _) = await paidWithWht();
    final rows = await DriftTaxRepository(db).withheld();
    expect(
      rows.fold(0, (s, w) => s + w.amountMinor),
      500000,
      reason: 'Tax screen lists certificates to collect from this list',
    );
  });

  test('legacy WHT is a tax credit too, not a P&L cost', () {
    final entries = adjustmentEntries(
      categories: const {},
      withheld: [
        WithheldTax(
          sourceId: 1,
          at: DateTime.utc(2026, 11, 20),
          amountMinor: 500000,
          currency: 'KES',
        ),
      ],
    );
    final books = Books.of(
      const [],
      accounts: const [],
      categories: const {},
      journal: entries,
    );
    final pnl = profitAndLoss(
      books,
      ReportPeriod.thisMonth(linToday),
      categoryNames: const {},
      currency: 'KES',
    );
    expect(
      pnl.costsMinor,
      0,
      reason: 'the consulting path leaves WHT off the P&L',
    );
    expect(books.balanceOf(whtCredit, currency: 'KES'), 500000);
  });
}
