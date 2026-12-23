// DB-3: one transaction is claimed at most up to its amount, whichever
// feature claims it: a sale, a quick record, a consulting payment or a
// client credit. Figures worked out by hand. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/quick_records_repository.dart';
import 'package:pesaclarity/src/data/repositories/sales_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_claims.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/lin_biz_helpers.dart';

void main() {
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late int bank;
  late int cash;

  setUp(() async {
    db = await businessDb();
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
    cash = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Drawer',
            type: AccountType.cash,
            openingDate: DateTime.utc(2026, 10),
          ),
        );
  });

  Future<int> moneyIn(int minor) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: bank,
          occurredAt: DateTime.utc(2026, 11, 20, 8),
          amountMinor: minor,
          direction: TransactionDirection.inflow,
          source: TransactionSource.manual,
        ),
      );

  Future<void> sale(int t, int minor) async {
    final sales = DriftSalesRepository(db);
    await sales.recordPaid(
      at: DateTime.utc(2026, 11, 20, 8),
      method: SalePaymentMethod.mpesa,
      amountMinor: minor,
      transactionId: t,
      salesCategoryId: await sales.salesCategoryId(),
    );
  }

  test('a receipt of 100,000 already a sale of 100,000 cannot also pay a '
      'consulting invoice; the invoice stays owed 100,000', () async {
    final invoice = await issueKesInvoice(db);
    final t = await moneyIn(10000000);
    await sale(t, 10000000);
    await expectLater(
      repo.recordPayment(
        invoice,
        on: CalendarDate(2026, 11, 20),
        at: linNow,
        paidMinor: 10000000,
        transactionId: t,
      ),
      throwsA(isA<AllocationExceedsTransaction>()),
    );
    expect(
      (await repo.account(invoice)).outstandingMinorOn(linToday),
      10000000,
    );
    expect(await transactionClaims(db, only: t), {t: 10000000});
  });

  test('100,000 in: a 40,000 sale leaves 60,000 to pay an invoice, not '
      '70,000', () async {
    final invoice = await issueKesInvoice(db);
    final t = await moneyIn(10000000);
    await sale(t, 4000000);
    await expectLater(
      repo.recordPayment(
        invoice,
        on: CalendarDate(2026, 11, 20),
        at: linNow,
        paidMinor: 7000000,
        transactionId: t,
      ),
      throwsA(isA<AllocationExceedsTransaction>()),
    );
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 6000000,
      transactionId: t,
    );
    expect((await repo.account(invoice)).outstandingMinorOn(linToday), 4000000);
    expect(await transactionClaims(db, only: t), {t: 10000000});
  });

  test('"Customer paid" cannot take a receipt that pays a consulting '
      'invoice: the customer still owes 2,000', () async {
    final invoice = await issueKesInvoice(db);
    final t = await moneyIn(10000000);
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 10000000,
      transactionId: t,
    );
    await db
        .into(db.lentLoans)
        .insert(
          LentLoansCompanion.insert(
            person: 'Sample Customer',
            amountMinor: 200000,
            lentOn: DateTime.utc(2026, 11, 1),
          ),
        );
    final records = DriftQuickRecordsRepository(db);
    final id = await records.gotPaid(
      at: DateTime.utc(2026, 11, 20, 8),
      amountMinor: 200000,
      method: SalePaymentMethod.bank,
      customer: 'Sample Customer',
      categoryId: (await db.select(db.categories).get()).first.id,
      cashAccountId: cash,
    );
    await records.link(id, t);
    final record = await (db.select(
      db.quickRecords,
    )..where((r) => r.id.equals(id))).getSingle();
    expect(record.transactionId, isNull);
    expect(await db.select(db.loanPayments).get(), isEmpty);
  });

  test('a consulting payment reversed frees its receipt for a sale', () async {
    final invoice = await issueKesInvoice(db);
    final t = await moneyIn(10000000);
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 10000000,
      transactionId: t,
    );
    await repo.reversePayment(
      [for (final p in await repo.paymentsOf(invoice)) p.id],
      on: CalendarDate(2026, 11, 21),
      reason: 'Linked to the wrong invoice',
      at: linNow,
    );
    expect(await transactionClaims(db, only: t), isEmpty);
    final other = await issueKesInvoice(db);
    await repo.recordPayment(
      other,
      on: CalendarDate(2026, 11, 21),
      at: linNow,
      paidMinor: 10000000,
      transactionId: t,
    );
    expect((await repo.account(other)).outstandingMinorOn(linToday), 0);
  });
}
