// DB-7: Consulting Home "Received" is the money that actually landed from
// clients in the month: invoice payments (cash only), receipts kept as the
// client's credit, and receipts outside an invoice, each counted once.
// Every expected figure below is worked out by hand from the synthetic
// events in the test. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/application/home_providers.dart';

import '../../helpers/lin_biz_helpers.dart';

void main() {
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late int bank;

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
  });

  Future<int> moneyIn(int minor, CalendarDate on) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: bank,
          occurredAt: on.startInstant.add(const Duration(hours: 8)),
          amountMinor: minor,
          direction: TransactionDirection.inflow,
          source: TransactionSource.manual,
        ),
      );

  Future<Map<String, int>> november() => repo.receivedBetween(
    CalendarDate(2026, 11, 1),
    CalendarDate(2026, 11, 30),
  );

  test('invoice 100,000 paid 94,500 cash, 5,000 withheld, 500 charge: '
      'Received 94,500 on Home', () async {
    final invoice = await issueKesInvoice(db);
    final t = await moneyIn(9450000, CalendarDate(2026, 11, 20));
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 9450000,
      withheldMinor: 500000,
      bankChargeMinor: 50000,
      transactionId: t,
    );
    // 100,000 = 94,500 cash + 5,000 tax credit + 500 cost.
    expect((await repo.account(invoice)).outstandingMinorOn(linToday), 0);
    final home = await linContainer(db).read(consultingHomeProvider.future);
    expect(home.received, {'KES': 9450000});
  });

  test('a payment in October is not received in November', () async {
    final invoice = await issueKesInvoice(
      db,
      workOn: CalendarDate(2026, 10, 2),
      issueOn: CalendarDate(2026, 10, 5),
    );
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 10, 30),
      at: linNow,
      paidMinor: 10000000,
    );
    expect(await november(), isEmpty);
    expect(
      await repo.receivedBetween(
        CalendarDate(2026, 10, 1),
        CalendarDate(2026, 10, 31),
      ),
      {'KES': 10000000},
    );
  });

  test('overpaid: 110,000 landed for a 100,000 invoice; Received 110,000 '
      '(100,000 payment + 10,000 credit)', () async {
    final invoice = await issueKesInvoice(db);
    final t = await moneyIn(11000000, CalendarDate(2026, 11, 20));
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 10000000,
      overpaidMinor: 1000000,
      transactionId: t,
    );
    expect(await november(), {'KES': 11000000});
  });

  test('a receipt of 30,000 kept as credit and later applied to an invoice '
      'is received once: 30,000, not 60,000', () async {
    final invoice = await issueKesInvoice(db);
    final clientId = (await repo.invoice(invoice)).clientId!;
    final t = await moneyIn(3000000, CalendarDate(2026, 11, 3));
    await repo.recordUnappliedReceipt(
      clientId,
      amountMinor: 3000000,
      currency: 'KES',
      on: CalendarDate(2026, 11, 3),
      at: linNow,
      transactionId: t,
    );
    await repo.applyClientCredit(
      invoice,
      amountMinor: 3000000,
      on: CalendarDate(2026, 11, 10),
      at: linNow,
    );
    expect(await november(), {'KES': 3000000});
    expect((await repo.account(invoice)).outstandingMinorOn(linToday), 7000000);
  });

  test('a payment recorded unlinked, then matched to its bank line, is '
      'received once', () async {
    final invoice = await issueKesInvoice(db);
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 10000000,
    );
    final t = await moneyIn(10000000, CalendarDate(2026, 11, 20));
    final unlinked = (await repo.paymentsOf(invoice)).single;
    await repo.matchPayment(unlinked.id, transactionId: t, at: linNow);
    expect(await november(), {'KES': 10000000});
  });

  test('a bounced payment of 40,000 leaves Received at 0', () async {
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
    expect(await november(), isEmpty);
  });

  test('a receipt outside an invoice counts; the same transaction already '
      'paying an invoice does not count twice', () async {
    final invoice = await issueKesInvoice(db);
    final clientId = (await repo.invoice(invoice)).clientId!;
    final t = await moneyIn(10000000, CalendarDate(2026, 11, 20));
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 10000000,
      transactionId: t,
    );
    Future<void> receipt(int minor, int? transactionId) => db
        .into(db.clientReceipts)
        .insert(
          ClientReceiptsCompanion.insert(
            clientId: clientId,
            receivedOn: 20261122,
            amountMinor: minor,
            currency: 'KES',
            transactionId: Value(transactionId),
            createdAt: linNow,
          ),
        );
    // The same 100,000 also noted as a receipt: not new money.
    await receipt(10000000, t);
    // 20,000 paid outside an invoice, in cash.
    await receipt(2000000, null);
    expect(await november(), {'KES': 12000000});
  });
}
