// DB architecture audit T3: the older invoices feature (invoicesProvider,
// owedTotalsProvider, InvoicesController.matchPayments) reads and writes
// the same invoices and invoice_payments tables as consulting billing, with
// its own rules. Today's Home "owed" card and the background matcher
// (invoiceMatcherProvider, on in every Business space) use them. Each test
// asserts the CORRECT behaviour; a failure confirms the defect. Synthetic
// data only.
// Moved from test_audit (T-1). T3-L3 is set to decision D-7 (28 Dec
// 2026): the background matcher leaves a consulting invoice to consulting,
// so neither receipt is applied and the invoice is still owed.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/currency/currency_service.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/year_review_queries.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/documents/invoice.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';

import '../../helpers/test_app.dart';

const _space = Space(
  id: 'consult',
  name: 'Sample Consulting',
  kind: SpaceKind.business,
);

void main() {
  late AppDatabase db;
  late ProviderContainer c;
  late ConsultingBillingRepository repo;
  late int bank;
  late int client;
  final at = DateTime.utc(2026, 11, 1, 9);
  final now = DateTime.utc(2026, 12, 18, 9);
  final today = CalendarDate(2026, 12, 18);

  setUp(() async {
    db = openTestDatabase();
    await db.becomeSpace(SpaceKind.business);
    c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        activeSpaceProvider.overrideWithValue(_space),
        currencyConverterProvider.overrideWithValue(
          const CurrencyConverter(base: 'KES'),
        ),
      ],
    );
    addTearDown(c.dispose);
    repo = ConsultingBillingRepository(db);
    bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 10),
          ),
        );
    client = await repo.addClient(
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
  });

  /// A KES 100,000 consulting invoice for [month]; issued unless [draft].
  Future<int> invoice(int month, {bool draft = false}) async {
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, month, 2),
      minutes: 480,
      task: 'Advisory',
      at: at,
    );
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, month, 1),
      to: CalendarDate(2026, month, 28),
      requestId: 'inv-$month',
      at: at,
      reference: 'KES',
    );
    if (!draft) await repo.issue(id, on: CalendarDate(2026, month, 28));
    return id;
  }

  Future<int> moneyIn(DateTime on) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: bank,
          occurredAt: on,
          amountMinor: 10000000,
          direction: TransactionDirection.inflow,
          source: TransactionSource.manual,
          counterpartyName: const Value('Northwind Ltd'),
        ),
      );

  test('T3-L1 a discarded consulting draft is not owed on Home', () async {
    final draft = await invoice(10, draft: true);
    await repo.discardDraft(draft);
    expect((await repo.invoice(draft)).status, 'void');
    final views = await c.read(invoicesProvider.future);
    final open = [
      for (final v in views)
        if (v.status != InvoiceStatus.paid) v.invoice.number,
    ];
    // owedTotalsProvider (Today's Home card) sums exactly these.
    expect(open, isEmpty);
  });

  test('T3-L2 a reversed consulting payment leaves the invoice unpaid in '
      'the older invoice list too', () async {
    final id = await invoice(10);
    final t = await moneyIn(DateTime.utc(2026, 11, 20, 8));
    await repo.recordPayment(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 10000000,
      transactionId: t,
    );
    final paid = (await repo.paymentsOf(id)).single;
    await repo.reverseAllocation(
      paid.id,
      on: CalendarDate(2026, 11, 22),
      reason: 'Linked to the wrong invoice',
      at: at,
    );
    expect((await repo.account(id)).paidMinorOn(today), 0);
    final view = (await c.read(invoicesProvider.future))
        .singleWhere((v) => v.invoice.id == id);
    // invoicesProvider sums applied_minor of every non-onSale row,
    // reversal rows included (invoice_providers.dart:80-83).
    expect(view.paidMinor, 0);
  });

  test('T3-L3 the background matcher applies neither receipt to a '
      'consulting invoice; it stays owed', () async {
    final id = await invoice(10);
    await moneyIn(DateTime.utc(2026, 11, 20, 8));
    final controller = c.read(invoicesControllerProvider);
    await controller.matchPayments();
    // Next month the same client pays the same amount for something else.
    await moneyIn(DateTime.utc(2026, 12, 1, 8));
    c.invalidate(invoicesProvider);
    await controller.matchPayments();
    final live = await (db.select(
      db.invoicePayments,
    )..where((p) => p.invoiceId.equals(id))).get();
    final journal = JournalRepository(db, clock: () => now);
    await journal.sync();
    var owed = 0;
    for (final p in await db.select(db.postings).get()) {
      if (p.account == BookAccount.owedToYou.key) owed += p.amountMinor;
    }
    // Was 1 payment and 0 owed; changed by D-7.
    expect(
      {'payments on the invoice': live.length, 'Owed to you': owed},
      {'payments on the invoice': 0, 'Owed to you': 10000000},
    );
  });

  test('T3-L4 Your year shows a paid consulting invoice as paid, and leaves '
      'out a discarded draft', () async {
    final id = await invoice(10);
    final draft = await invoice(11, draft: true);
    await repo.discardDraft(draft);
    final t = await moneyIn(DateTime.utc(2026, 11, 20, 8));
    await repo.recordPayment(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 10000000,
      transactionId: t,
    );
    // wrapInvoices (year_review_queries.dart:11) reads every invoice row and
    // finds "paid" only through sale_payments and loan_payments.
    final wrap = await wrapInvoices(db, from: CalendarDate(2026, 1, 1));
    expect(wrap.map((w) => w.paidOn).toList(), [CalendarDate(2026, 11, 20)]);
  });
}
