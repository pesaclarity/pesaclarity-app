// L2 lineage: "what clients owe" has three readers for one consulting
// invoice.
//   1. Consulting Home / Invoices: invoiceRowsProvider -> InvoiceAccount
//      (invoice_payments, reversals netted).
//   2. Books: booksProvider -> journal Owed to you (consulting postings).
//   3. Business Home "Hours" card and the older Invoices screen:
//      invoicesProvider / owedTotalsProvider -> InvoicesRepository.all()
//      and .payments(), which read EVERY invoice row (consulting ones too)
//      and add every invoice_payments row's appliedMinor, so a reversal
//      row (a copy of the payment) counts as a second payment.
// For one invoice, one scope and one date the three must agree.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/year_review_queries.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';
import 'package:pesaclarity/src/features/consulting/application/invoice_providers.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_providers.dart';

import '../test/helpers/lin_biz_helpers.dart';

void main() {
  Future<({int consulting, int books, int legacyLeft, int legacyWaiting})>
  owedReadings(AppDatabase db, int invoice) async {
    final c = linContainer(db);
    final row = (await c.read(invoiceRowsProvider(null).future))
        .singleWhere((r) => r.id == invoice);
    final books = await c.read(booksProvider.future);
    final legacy = (await c.read(invoicesProvider.future))
        .singleWhere((v) => v.invoice.id == invoice);
    final totals = c.read(owedTotalsProvider)!;
    return (
      consulting: row.outstandingMinor,
      books: books.balanceOf(BookAccount.owedToYou, currency: 'KES'),
      legacyLeft: legacy.leftMinor,
      legacyWaiting: totals.waitingMinor,
    );
  }

  test('control: an unpaid invoice reads the same everywhere', () async {
    final db = await businessDb();
    final invoice = await issueKesInvoice(db);
    final r = await owedReadings(db, invoice);
    expect(r.consulting, 10000000);
    expect(r.books, 10000000);
    expect(r.legacyLeft, 10000000);
    expect(r.legacyWaiting, 10000000);
  });

  test('a reversed payment: the invoice is owed again everywhere', () async {
    final db = await businessDb();
    final repo = ConsultingBillingRepository(db);
    final invoice = await issueKesInvoice(db);
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 10000000,
    );
    await repo.reversePayment(
      [for (final p in await repo.paymentsOf(invoice)) p.id],
      on: CalendarDate(2026, 11, 21),
      reason: 'Bounced',
      at: linNow,
    );
    final r = await owedReadings(db, invoice);
    expect(r.consulting, 10000000, reason: 'consulting nets the reversal');
    expect(r.books, 10000000, reason: 'the journal nets the reversal');
    // Business Home's owed card and the older Invoices list.
    expect(r.legacyLeft, 10000000, reason: 'reversal counted as a payment');
    expect(r.legacyWaiting, 10000000);
  });

  test('a part payment then its reversal: still owed in full', () async {
    final db = await businessDb();
    final repo = ConsultingBillingRepository(db);
    final invoice = await issueKesInvoice(db);
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 4000000,
    );
    await repo.reversePayment(
      [for (final p in await repo.paymentsOf(invoice)) p.id],
      on: CalendarDate(2026, 11, 21),
      reason: 'Recalled',
      at: linNow,
    );
    final r = await owedReadings(db, invoice);
    expect(r.consulting, 10000000);
    expect(r.legacyLeft, r.consulting, reason: 'legacy reads 2,000,000');
  });

  // Your year (Wrapped): wrapInvoices (year_review_queries.dart:11-63)
  // reads InvoicesRepository.all() and decides "paid on" from sales,
  // sale_payments and loan_payments only, never invoice_payments. A
  // consulting invoice paid in full reads as never paid.
  test('Your year: a consulting invoice paid in full has a paid day', () async {
    final db = await businessDb();
    final invoice = await issueKesInvoice(db);
    await ConsultingBillingRepository(db).recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 10000000,
    );
    final wraps = await wrapInvoices(db, from: CalendarDate(2026, 1, 1));
    expect(wraps, hasLength(1));
    expect(wraps.single.paidOn, CalendarDate(2026, 11, 20));
  });
}
