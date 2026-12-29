// DB architecture audit T3 (business, consulting, tax): withholding tax
// is stored in withheld_taxes, in invoice_payments (kind withheldTax,
// certificate_base_minor) and in invoices.withheld_minor, and reaches the
// Books by two engines with two different accounts. Each test asserts the
// CORRECT behaviour; a failure confirms the defect. Synthetic data only.
// Moved from test_audit (T-1). T3-W3 is set to decision D-7 (28 Dec
// 2026): with no debt named, withholding relieves nothing, rather than
// the invoice the reviewer expected.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/tax_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/tax/application/tax_providers.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late JournalRepository journal;
  final at = DateTime.utc(2026, 11, 1, 9);
  const whtCredit = BookAccount.fixed(BookAccountKind.withholdingTaxCredit);

  setUp(() async {
    db = openTestDatabase();
    await db.becomeSpace(SpaceKind.business);
    journal = JournalRepository(db, clock: () => DateTime.utc(2026, 12, 2));
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 10),
          ),
        );
  });

  Future<int> raw(BookAccount a) async {
    var sum = 0;
    for (final p in await db.select(db.postings).get()) {
      if (p.account == a.key && p.currency == 'KES') sum += p.amountMinor;
    }
    return sum;
  }

  test('T3-W1 withholding recorded on the older invoice path is a '
      'withholding tax credit (asset), as on the consulting path', () async {
    // InvoicePaymentsController._withhold and InvoicesController._match call
    // TaxRepository.withhold; adjustment_postings.dart posts it
    // Dr Tax (expense) / Cr Owed to you. Consulting posts the same fact
    // Dr Withholding tax credit (asset) (books_journal.dart:35).
    await DriftTaxRepository(db).withhold(
      person: 'Sample Client',
      amountMinor: 500000,
      at: DateTime.utc(2026, 11, 20, 8),
    );
    await journal.sync();
    expect(
      {
        'tax expense': await raw(BookAccount.tax),
        'WHT credit': await raw(whtCredit),
      },
      {'tax expense': 0, 'WHT credit': 500000},
    );
  });

  test('T3-W2 the tax screen counts withholding recorded on a consulting '
      'invoice', () async {
    final repo = ConsultingBillingRepository(db);
    final client = await repo.addClient(
      name: 'Northwind Sample',
      defaultCurrency: 'KES',
      at: at,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: 10000000,
      currency: 'KES',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, 10, 2),
      minutes: 480,
      task: 'Advisory',
      at: at,
    );
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: CalendarDate(2026, 10, 31),
      requestId: 'inv-wht',
      at: at,
      reference: 'KES',
    );
    await repo.issue(id, on: CalendarDate(2026, 10, 31));
    await repo.recordPayment(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 9500000,
      withheldMinor: 500000,
      certificate: 'TEST-CERT-0001',
    );
    final wht = await (db.select(
      db.invoicePayments,
    )..where((p) => p.kind.equals('withheldTax'))).getSingle();
    await repo.setCertificateAmount(wht.id, 500000);
    final entries = await journal.entries();
    final books = Books.of(
      const [],
      accounts: const [],
      categories: const {},
      journal: entries,
    );
    // The Books hold the credit...
    expect(books.balanceOf(whtCredit, currency: 'KES'), 500000);
    // ...but taxFigures (tax_providers.dart:174-178) counts only
    // JournalSource.withheld lines on the Tax account.
    final f = taxFigures(
      books,
      from: DateTime.utc(2026),
      to: DateTime.utc(2027),
      currency: 'KES',
    );
    expect(f.withheldMinor, 500000);
  });

  test('T3-W3 withholding with no debt named relieves none, not the oldest '
      'debt of anyone with the same name', () async {
    Future<int> loan(int minor, DateTime on) => db
        .into(db.lentLoans)
        .insert(
          LentLoansCompanion.insert(
            person: 'Sample Client',
            amountMinor: minor,
            lentOn: on,
          ),
        );
    final older = await loan(10000000, DateTime.utc(2026, 9, 2));
    final invoiceTwo = await loan(5000000, DateTime.utc(2026, 11, 2));
    // KES 5,000 withheld from invoice two's payment. withhold() names no
    // invoice, so it comes off neither debt: matching by name alone would
    // take it off the older one (D-7).
    await DriftTaxRepository(db).withhold(
      person: 'Sample Client',
      amountMinor: 500000,
      at: DateTime.utc(2026, 11, 20, 8),
    );
    final paid = {
      for (final p in await db.select(db.loanPayments).get())
        p.lentLoanId: p.amountMinor,
    };
    // Was {invoiceTwo: 500000}; changed by D-7.
    expect(paid, isEmpty, reason: 'loans $older and $invoiceTwo');
  });
}
