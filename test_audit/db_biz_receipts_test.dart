// DB architecture audit T3 (business, consulting, tax): one client
// payment reaches the Books and the screens through more than one table.
// Each test asserts the CORRECT behaviour; a failure confirms the defect.
// Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/category_seeds.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/sales_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/spaces/space_categories.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../test/helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late JournalRepository journal;
  late int bank;
  final at = DateTime.utc(2026, 11, 1, 9);
  const toMatch = BookAccount.fixed(BookAccountKind.paymentsToMatch);
  const fees = BookAccount.fixed(BookAccountKind.professionalFees);

  setUp(() async {
    db = openTestDatabase();
    await db.becomeSpace(SpaceKind.business);
    repo = ConsultingBillingRepository(db);
    journal = JournalRepository(db, clock: () => DateTime.utc(2026, 12, 2));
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

  /// A KES consulting invoice of KES 100,000, issued 31 Oct 2026.
  Future<int> invoice() async {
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
      requestId: 'inv-kes',
      at: at,
      reference: 'KES',
    );
    await repo.issue(id, on: CalendarDate(2026, 10, 31));
    return id;
  }

  Future<int> moneyIn(int minor, {int? categoryId}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: bank,
          occurredAt: DateTime.utc(2026, 11, 20, 8),
          amountMinor: minor,
          direction: TransactionDirection.inflow,
          source: TransactionSource.manual,
          categoryOverrideId: Value(categoryId),
        ),
      );

  /// Debit-positive stored balance of [a] in KES.
  Future<int> raw(BookAccount a) async {
    var sum = 0;
    for (final p in await db.select(db.postings).get()) {
      if (p.account == a.key && p.currency == 'KES') sum += p.amountMinor;
    }
    return sum;
  }

  test('T3-R1 a payment filed under Customer payments and linked to a '
      'consulting invoice relieves the receivable once', () async {
    final id = await invoice();
    final customerPayments = await ensureCategory(db, customerPaymentsSeed);
    final t = await moneyIn(10000000, categoryId: customerPayments);
    await repo.recordPayment(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 10000000,
      transactionId: t,
    );
    await journal.sync();
    expect(await journal.unbalanced(), isEmpty);
    // The invoice is settled in consulting...
    expect(
      (await repo.account(id)).outstandingMinorOn(CalendarDate(2026, 12, 1)),
      0,
    );
    // ...so the Books must agree: Owed to you 0, nothing left to match.
    expect(await raw(fees), -10000000);
    expect(await raw(BookAccount.money(bank)), 10000000);
    // Receivable credited by the transaction (Customer payments role) AND
    // by the allocation; replaceLinkedIncome finds no income line to swap.
    expect(
      {
        'owedToYou': await raw(BookAccount.owedToYou),
        'paymentsToMatch': await raw(toMatch),
      },
      {'owedToYou': 0, 'paymentsToMatch': 0},
    );
  });

  test('T3-R2 Consulting Home "received this month" counts invoice '
      'payments, not only payments outside an invoice', () async {
    final id = await invoice();
    final t = await moneyIn(10000000);
    await repo.recordPayment(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 10000000,
      transactionId: t,
    );
    // consultingHomeProvider.received reads receivedBetween (home_providers
    // .dart:100), which reads client_receipts only.
    expect(
      await repo.receivedBetween(
        CalendarDate(2026, 11, 1),
        CalendarDate(2026, 11, 30),
      ),
      {'KES': 10000000},
    );
  });

  test('T3-R3 money already claimed by a Sell sale cannot also pay a '
      'consulting invoice', () async {
    final id = await invoice();
    final sales = DriftSalesRepository(db);
    final t = await moneyIn(10000000);
    await sales.recordPaid(
      at: DateTime.utc(2026, 11, 20, 8),
      method: SalePaymentMethod.mpesa,
      amountMinor: 10000000,
      transactionId: t,
      salesCategoryId: await sales.salesCategoryId(),
    );
    // _takenFrom (consulting_billing_repository.dart:2442) counts only
    // invoice_payments and client_credits; sale_payments and quick_records
    // claims on the same transaction are invisible to it.
    Object? refused;
    try {
      await repo.recordPayment(
        id,
        on: CalendarDate(2026, 11, 20),
        at: at,
        paidMinor: 10000000,
        transactionId: t,
      );
    } on Object catch (e) {
      refused = e;
    }
    final saleTotal = (await db.select(db.sales).get()).fold(
      0,
      (s, r) => s + r.totalMinor,
    );
    final consulted = (await repo.account(id))
        .paidMinorOn(CalendarDate(2026, 12, 1));
    expect(
      refused,
      isNotNull,
      reason:
          'one KES 100,000 receipt is now a sale of $saleTotal and an '
          'invoice payment of $consulted',
    );
  });
}
