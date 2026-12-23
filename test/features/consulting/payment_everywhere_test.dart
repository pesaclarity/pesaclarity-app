// Cross-feature acceptance (DB-4, DB-6, DB-7, DB-8, DB-32): one consulting
// invoice of KES 100,000, paid on 20 Nov as 94,500 into the bank (filed as
// Customer payments), 5,000 withheld and a 500 bank charge, reads the same
// on every screen for the same space, month and currency. Every figure is
// worked out by hand. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/category_seeds.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/business_report.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/spaces/space_categories.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';
import 'package:pesaclarity/src/features/business_insights/application/business_report_providers.dart';
import 'package:pesaclarity/src/features/consulting/application/home_providers.dart';
import 'package:pesaclarity/src/features/consulting/application/invoice_providers.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/features/tax/application/tax_providers.dart';

import '../../helpers/lin_biz_helpers.dart';

const _studio = Space(
  id: 'studio',
  name: 'Sample Studio',
  kind: SpaceKind.business,
);

void main() {
  test('invoice 100,000; 94,500 cash, 5,000 withheld, 500 charge', () async {
    final db = await businessDb();
    final bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Bank',
            type: AccountType.bank,
            openingBalanceMinor: const Value(0),
            openingDate: DateTime.utc(2026, 10),
          ),
        );
    final invoice = await issueKesInvoice(db);
    final t = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: bank,
            occurredAt: DateTime.utc(2026, 11, 20, 8),
            amountMinor: 9450000,
            direction: TransactionDirection.inflow,
            source: TransactionSource.manual,
            categoryOverrideId: Value(
              await ensureCategory(db, customerPaymentsSeed),
            ),
          ),
        );
    await ConsultingBillingRepository(db).recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 9450000,
      withheldMinor: 500000,
      bankChargeMinor: 50000,
      transactionId: t,
    );
    final c = linContainer(
      db,
      extra: [activeSpaceProvider.overrideWithValue(_studio)],
    );
    final keep = c.listen(spaceSummaryProvider.future, (_, _) {});
    addTearDown(keep.close);

    // Received this month: the cash that landed.
    final home = await c.read(consultingHomeProvider.future);
    expect(home.received, {'KES': 9450000});
    // Owed: nothing, in consulting, the older list and the Books.
    final row = (await c.read(invoiceRowsProvider(null).future))
        .singleWhere((r) => r.id == invoice);
    expect(row.outstandingMinor, 0);
    final legacy = (await c.read(invoicesProvider.future))
        .singleWhere((v) => v.invoice.id == invoice);
    expect(legacy.leftMinor, 0);
    final books = await c.read(booksProvider.future);
    expect(books.balanceOf(BookAccount.owedToYou, currency: 'KES'), 0);
    // The bank once: +94,500; nothing left to match.
    expect(books.balanceOf(BookAccount.money(bank), currency: 'KES'), 9450000);
    expect(
      books.balanceOf(
        const BookAccount.fixed(BookAccountKind.paymentsToMatch),
        currency: 'KES',
      ),
      0,
    );
    // Tax withheld: 5,000.
    final tax = taxFigures(
      books,
      from: CalendarDate(2026, 1, 1).startInstant,
      to: linToday.addDays(1).startInstant,
      currency: 'KES',
    );
    expect(tax.withheldMinor, 500000);
    // Profit: fees 100,000 less the 500 charge, on Home, the Pay yourself
    // sheet and Insights alike.
    final pnl = await c.read(
      businessProfitProvider(ReportPeriod.thisMonth(linToday)).future,
    );
    expect(pnl.profitMinor, 9950000);
    expect((await keep.read())!.figureMinor, 9950000);
    expect(tax.profitMinor, 9950000);
  });
}
