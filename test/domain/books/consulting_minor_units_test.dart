import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/consulting/billing/books_journal.dart';
import 'package:pesaclarity/src/domain/consulting/billing/books_posting.dart';

// Release gate §1 (2026-12-15): minor units per currency in the Books
// (JPY 0 decimals, KWD 3), one carrying-value policy for invoices with
// two rates, and same-currency foreign settlement at carrying value (its
// cost, doc 16 §5.1).
// Synthetic data only.
void main() {
  const owed = ConsultingBook.owedToYou;
  const fees = ConsultingBook.professionalFees;
  const gain = ConsultingBook.realisedFxGain;

  void balanced(InvoiceBooks books) {
    for (final p in books.postings) {
      expect(p.functionalTotal, 0, reason: p.source);
    }
  }

  PostableAllocation pay(int id, int applied, int received, String currency) =>
      PostableAllocation(
        id: id,
        day: 20261115,
        kind: 'payment',
        appliedMinor: applied,
        receivedMinor: received,
        receivedCurrency: currency,
        linked: true,
      );

  test('JPY invoice (0 decimals) books KES at the accounting rate', () {
    // JPY 100,000 at 0.88 = KES 88,000.00; settled by KES 90,000.00.
    final books = postInvoice(
      const PostableInvoice(
        id: 1,
        issuedOn: 20261031,
        currency: 'JPY',
        functionalCurrency: 'KES',
        feesMinor: 100000,
        accountingRateMicros: 880000,
      ),
      allocations: [pay(1, 100000, 9000000, 'KES')],
    );
    balanced(books);
    expect(books.postings.first.lines.first.functionalMinor, 8800000);
    expect(books.balance(fees, 'JPY'), (-100000, -8800000));
    expect(books.balance(owed, 'JPY'), (0, 0));
    expect(books.balance(gain, 'KES'), (-200000, -200000));
  });

  test('KWD invoice (3 decimals) books KES at the accounting rate', () {
    // KWD 1,000.000 at 420.50 = KES 420,500.00.
    final books = postInvoice(
      const PostableInvoice(
        id: 2,
        issuedOn: 20261031,
        currency: 'KWD',
        functionalCurrency: 'KES',
        feesMinor: 1000000,
        accountingRateMicros: 420500000,
      ),
      allocations: [pay(1, 400000, 16900000, 'KES')],
    );
    balanced(books);
    expect(books.balance(fees, 'KWD'), (-1000000, -42050000));
    // KWD 400.000 relieved at 420.50 = KES 168,200.00.
    expect(books.balance(owed, 'KWD'), (600000, 42050000 - 16820000));
    expect(books.balance(gain, 'KES'), (-80000, -80000));
  });

  test('journal rates turn each currency back into its functional value', () {
    final books = postInvoice(
      const PostableInvoice(
        id: 3,
        issuedOn: 20261031,
        currency: 'JPY',
        functionalCurrency: 'KES',
        feesMinor: 123457,
        accountingRateMicros: 880000,
      ),
    );
    final entries = consultingJournalEntries(
      books.postings.first,
      sourceId: 3,
      prefix: 'invoice',
      functionalCurrency: 'KES',
    );
    final e = entries.single;
    for (final (i, l) in e.entry.lines.indexed) {
      expect((l.amountMinor * e.rates[i]! / 1e6).round().abs(), 10864216);
    }
  });

  test('two rates on one invoice: a part relieves its share of carrying', () {
    // Fees EUR 1,000.00 at 147.34 (KES 147,340.00) and a reimbursement
    // EUR 100.00 at 150.00 (KES 15,000.00): carrying KES 162,340.00 for
    // EUR 1,100.00. EUR 550.00 relieves half: KES 81,170.00.
    final books = postInvoice(
      const PostableInvoice(
        id: 4,
        issuedOn: 20261031,
        currency: 'EUR',
        functionalCurrency: 'KES',
        feesMinor: 100000,
        accountingRateMicros: 147340000,
        reimbursementRateMicros: 150000000,
        costs: [PostableCost(10000, 'on_behalf')],
      ),
      allocations: [
        pay(1, 55000, 8150000, 'KES'),
        const PostableAllocation(
          id: 2,
          day: 20261120,
          kind: 'payment',
          appliedMinor: 55000,
          receivedMinor: 8117000,
          receivedCurrency: 'KES',
          linked: true,
        ),
      ],
    );
    balanced(books);
    expect(books.balance(owed, 'EUR'), (0, 0));
    expect(books.balance(gain, 'KES'), (-33000, -33000));
    expect(books.balance(ConsultingBook.realisedFxLoss, 'KES'), (0, 0));
  });

  test('EUR received for a EUR invoice: cash at carrying value, no FX yet', () {
    final books = postInvoice(
      const PostableInvoice(
        id: 6,
        issuedOn: 20261031,
        currency: 'EUR',
        functionalCurrency: 'KES',
        feesMinor: 100000,
        accountingRateMicros: 147340000,
      ),
      allocations: [pay(1, 100000, 100000, 'EUR')],
    );
    balanced(books);
    expect(books.balance(ConsultingBook.bank, 'EUR'), (100000, 14734000));
    expect(books.balance(gain, 'KES'), (0, 0));
  });
}
