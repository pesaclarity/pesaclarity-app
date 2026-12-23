// DB-5 and DB-6: the older invoices feature never writes onto a consulting
// invoice, never settles one invoice twice, counts no draft or void
// invoice as owed and nets a reversed payment. Each figure is worked out
// by hand from the synthetic events. Synthetic data only.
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
import 'package:pesaclarity/src/features/invoices/application/invoice_payments.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';

import '../../helpers/lin_biz_helpers.dart';

const _space = Space(
  id: 'biz',
  name: 'Sample Studio',
  kind: SpaceKind.business,
);

void main() {
  late AppDatabase db;
  late ProviderContainer c;
  late ConsultingBillingRepository repo;
  late int bank;

  setUp(() async {
    db = await businessDb();
    c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => linNow),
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
  });

  Future<int> moneyIn(int minor, DateTime at, {String from = 'Sample'}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: bank,
          occurredAt: at,
          amountMinor: minor,
          direction: TransactionDirection.inflow,
          source: TransactionSource.manual,
          counterpartyName: Value(from),
        ),
      );

  Future<int> owedInBooks() async {
    await JournalRepository(db, clock: () => linNow).sync();
    var owed = 0;
    for (final p in await db.select(db.postings).get()) {
      if (p.account == BookAccount.owedToYou.key) owed += p.amountMinor;
    }
    return owed;
  }

  test('the background matcher leaves a consulting invoice of 100,000 to '
      'consulting: nothing applied, still owed 100,000', () async {
    final invoice = await issueKesInvoice(db, client: 'Sample');
    await moneyIn(10000000, DateTime.utc(2026, 11, 20, 8));
    expect(await c.read(invoicesControllerProvider).matchPayments(), 0);
    expect(
      await (db.select(
        db.invoicePayments,
      )..where((p) => p.invoiceId.equals(invoice))).get(),
      isEmpty,
    );
    expect(
      (await repo.account(invoice)).outstandingMinorOn(linToday),
      10000000,
    );
    expect(await owedInBooks(), 10000000);
  });

  test('an older invoice of 50,000 without a credit sale is settled by the '
      'first matching receipt only', () async {
    final invoice = await db
        .into(db.invoices)
        .insert(
          InvoicesCompanion.insert(
            number: 'OLD-0001',
            client: 'Sample Traders',
            issuedOn: DateTime.utc(2026, 11, 2),
            billBy: 'hours',
            hoursDetail: 'total',
            withholding: 'none',
            feesMinor: 5000000,
            feesShownMinor: 5000000,
            createdAt: linNow,
          ),
        );
    await moneyIn(
      5000000,
      DateTime.utc(2026, 11, 10, 8),
      from: 'Sample Traders',
    );
    final controller = c.read(invoicesControllerProvider);
    expect(await controller.matchPayments(), 1);
    // Same client, same amount, a week later: a different payment.
    await moneyIn(
      5000000,
      DateTime.utc(2026, 11, 17, 8),
      from: 'Sample Traders',
    );
    c.invalidate(invoicesProvider);
    expect(await controller.matchPayments(), 0);
    final rows = await (db.select(
      db.invoicePayments,
    )..where((p) => p.invoiceId.equals(invoice))).get();
    expect(rows, hasLength(1));
    final view = (await c.read(invoicesProvider.future))
        .singleWhere((v) => v.invoice.id == invoice);
    expect(view.paidMinor, 5000000);
    expect(view.leftMinor, 0);
  });

  test('the older payment screen refuses a consulting invoice', () async {
    final invoice = await issueKesInvoice(db);
    final plan = await c.read(
      paymentPlanProvider(paymentKey([invoice])).future,
    );
    await expectLater(
      c
          .read(invoicePaymentsControllerProvider)
          .record(
            plan,
            appliedMinor: 10000000,
            arrivedMinor: 10000000,
            receivedMinor: 10000000,
            reference: null,
            bankCharge: false,
          ),
      throwsStateError,
    );
    expect(await repo.paymentsOf(invoice), isEmpty);
  });

  test('owed: 100,000 invoice, 40,000 paid and reversed, 30,000 paid: '
      '70,000 left in every reader', () async {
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
      reason: 'Bounced',
      at: linNow,
    );
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 24),
      at: linNow,
      paidMinor: 3000000,
    );
    final view = (await c.read(invoicesProvider.future))
        .singleWhere((v) => v.invoice.id == invoice);
    expect(view.paidMinor, 3000000);
    expect(view.leftMinor, 7000000);
    expect(c.read(owedTotalsProvider)!.waitingMinor, 7000000);
    expect((await repo.account(invoice)).outstandingMinorOn(linToday), 7000000);
    expect(await owedInBooks(), 7000000);
  });

  test('a discarded draft is not owed and is not in Your year', () async {
    final paid = await issueKesInvoice(db);
    await repo.recordPayment(
      paid,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 10000000,
    );
    final client = (await repo.invoice(paid)).clientId!;
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, 11, 9),
      minutes: 480,
      task: 'Advisory',
      at: linNow,
    );
    final draft = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 11, 6),
      to: CalendarDate(2026, 11, 30),
      requestId: 'guard-draft',
      at: linNow,
      reference: 'KES',
    );
    await repo.discardDraft(draft);
    final views = await c.read(invoicesProvider.future);
    expect([for (final v in views) v.invoice.id], [paid]);
    expect(views.single.status, InvoiceStatus.paid);
    expect(c.read(owedTotalsProvider)!.waitingMinor, 0);
    final wraps = await wrapInvoices(db, from: CalendarDate(2026, 1, 1));
    expect(wraps, hasLength(1));
    expect(wraps.single.paidOn, CalendarDate(2026, 11, 20));
  });
}
