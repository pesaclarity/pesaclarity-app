import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/tax_obligations_repository.dart';
import 'package:pesaclarity/src/domain/tax/tax_obligations.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

// Made-up figures (doc 15 §D.4): Turnover Tax of KES 3,000.00 for
// September and KES 4,500.00 for October 2026; one KRA payment of KES
// 9,000.00 made on 18 November.

void main() {
  late AppDatabase db;
  late TaxObligationsRepository repo;
  late int payment;
  final at = DateTime.utc(2026, 11, 20);

  setUp(() async {
    db = openTestDatabase();
    repo = TaxObligationsRepository(db);
    final account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026),
          ),
        );
    payment = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: DateTime.utc(2026, 11, 18, 9),
            amountMinor: 900000,
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.paybill),
            source: TransactionSource.sms,
            counterpartyName: const Value('KRA'),
          ),
        );
  });

  Future<int> tot(
    String period,
    CalendarDate due,
    int minor, {
    String v = '3',
  }) => repo.record(
    kind: ObligationKind.tot,
    period: period,
    dueOn: due,
    amountMinor: minor,
    packVersion: v,
    at: at,
  );

  test('kept with its pack version; a newer pack never rewrites it', () async {
    final id = await tot('2026-09', CalendarDate(2026, 10, 20), 300000);
    final again = await tot(
      '2026-09',
      CalendarDate(2026, 10, 20),
      999999,
      v: '4',
    );
    expect(again, id);
    final kept = (await repo.all()).single;
    expect(kept.amountMinor, 300000);
    expect(kept.packVersion, '3');
  });

  test('a late payment is suggested to the oldest obligation, and the '
      'overpayment stays a credit', () async {
    final sept = await tot('2026-09', CalendarDate(2026, 10, 20), 300000);
    final oct = await tot('2026-10', CalendarDate(2026, 11, 20), 450000);
    final s = suggestAllocation(900000, await repo.open());
    expect(s.parts, {sept: 300000, oct: 450000});
    expect(s.creditMinor, 150000);
    await repo.allocate(payment, paymentMinor: 900000, parts: s.parts);
    expect(await repo.open(), isEmpty);
    expect((await repo.allocatedByPayment())[payment], 750000);
    // The credit: 9,000.00 paid less 7,500.00 allocated.
    expect(900000 - (await repo.allocatedByPayment())[payment]!, 150000);
  });

  test('an old unpaid obligation stays owed when a smaller payment goes to '
      'it first', () async {
    final sept = await tot('2026-09', CalendarDate(2026, 10, 20), 300000);
    final oct = await tot('2026-10', CalendarDate(2026, 11, 20), 450000);
    await repo.allocate(payment, paymentMinor: 900000, parts: {oct: 450000});
    final open = await repo.open();
    expect(open.single.id, sept);
    expect(open.single.leftMinor, 300000);
  });

  test('more than the payment or the obligation has left is refused, and '
      'nothing is kept', () async {
    final sept = await tot('2026-09', CalendarDate(2026, 10, 20), 300000);
    final oct = await tot('2026-10', CalendarDate(2026, 11, 20), 450000);
    expect(
      () => repo.allocate(payment, paymentMinor: 900000, parts: {sept: 300001}),
      throwsStateError,
    );
    await repo.allocate(payment, paymentMinor: 900000, parts: {sept: 300000});
    expect(
      () => repo.allocate(
        payment,
        paymentMinor: 900000,
        parts: {oct: 450000, sept: 1},
      ),
      throwsStateError,
    );
    expect(await db.select(db.taxPaymentAllocations).get(), hasLength(1));
  });

  test('income class is asked, never defaulted', () async {
    final fees = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Example fees',
            type: CategoryType.income,
          ),
        );
    expect((await repo.unclassedIncome()).map((c) => c.id), contains(fees));
    await repo.setIncomeClass(fees, IncomeClass.professional);
    expect(
      (await repo.unclassedIncome()).map((c) => c.id),
      isNot(contains(fees)),
    );
    final row = await (db.select(
      db.categories,
    )..where((c) => c.id.equals(fees))).getSingle();
    expect(row.incomeClass, 'professional');
  });

  group('allocations checked against the canonical transaction', () {
    Future<int> tx({
      int minor = 900000,
      String currency = 'KES',
      TransactionDirection direction = TransactionDirection.outflow,
    }) async {
      final account = (await db.select(db.accounts).get()).first.id;
      return db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: account,
              occurredAt: DateTime.utc(2026, 11, 19, 9),
              amountMinor: minor,
              direction: direction,
              currency: Value(currency),
              source: TransactionSource.manual,
            ),
          );
    }

    test('the amount is the transaction\'s, not the caller\'s', () async {
      final sept = await tot('2026-09', CalendarDate(2026, 10, 20), 300000);
      final small = await tx(minor: 100000);
      await expectLater(
        repo.allocate(small, paymentMinor: 900000, parts: {sept: 300000}),
        throwsStateError,
      );
      expect(await db.select(db.taxPaymentAllocations).get(), isEmpty);
    });

    test(
      'another currency, money in, or a missing transaction: refused',
      () async {
        final sept = await tot('2026-09', CalendarDate(2026, 10, 20), 300000);
        final usd = await tx(currency: 'USD');
        final inflow = await tx(direction: TransactionDirection.inflow);
        for (final t in [usd, inflow, 9999]) {
          await expectLater(
            repo.allocate(t, paymentMinor: 900000, parts: {sept: 1000}),
            throwsStateError,
            reason: 'transaction $t',
          );
        }
        expect(await db.select(db.taxPaymentAllocations).get(), isEmpty);
      },
    );

    test('a deleted transaction is refused', () async {
      final sept = await tot('2026-09', CalendarDate(2026, 10, 20), 300000);
      final t = await tx();
      await db
          .into(db.deletedTransactions)
          .insert(
            DeletedTransactionsCompanion.insert(
              transactionId: Value(t),
              occurredAt: DateTime.utc(2026, 11, 19),
              deletedAt: at,
              snapshot: '{}',
            ),
          );
      await (db.delete(db.transactions)..where((r) => r.id.equals(t))).go();
      await expectLater(
        repo.allocate(t, paymentMinor: 900000, parts: {sept: 1000}),
        throwsStateError,
      );
    });

    test('never allocated twice past the payment', () async {
      final sept = await tot('2026-09', CalendarDate(2026, 10, 20), 300000);
      final oct = await tot('2026-10', CalendarDate(2026, 11, 20), 900000);
      await repo.allocate(payment, paymentMinor: 900000, parts: {oct: 800000});
      await expectLater(
        repo.allocate(payment, paymentMinor: 900000, parts: {sept: 100001}),
        throwsStateError,
      );
      // The same obligation twice in one call is one key: no doubling.
      expect((await repo.allocatedByPayment())[payment], 800000);
    });

    test('an allocation its transaction no longer covers is reported and '
        'not counted', () async {
      final sept = await tot('2026-09', CalendarDate(2026, 10, 20), 300000);
      await repo.allocate(payment, paymentMinor: 900000, parts: {sept: 300000});
      // The payment is later corrected to KES 2,000.00.
      await (db.update(db.transactions)..where((r) => r.id.equals(payment)))
          .write(const TransactionsCompanion(amountMinor: Value(200000)));
      final problems = await repo.allocationProblems();
      expect(problems.single.transactionId, payment);
      // Only what the payment holds counts: KES 1,000.00 still owed.
      expect((await repo.open()).single.leftMinor, 100000);
      // Nothing deleted.
      expect(await db.select(db.taxPaymentAllocations).get(), hasLength(1));
    });
  });
}
