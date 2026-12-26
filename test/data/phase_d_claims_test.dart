// Phase D, D3 (DB-3, DB-5, DB-6, DB-7), version 103: one claim table. Each
// record that takes money from a transaction (a sale payment, a quick
// record, a live invoice payment, a receipt outside an invoice) claims it
// through one live money allocation. A claim that does not fit (money
// already claimed, another currency) is left as it is and counts from its
// own row, so no figure moves: the expected difference is none. Synthetic
// data.
//
// A consulting invoice of 100,000 for work on 2 Nov, issued 5 Nov, is paid
// on 20 Nov by 100,000 into the bank, filed as Customer payments.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/category_seeds.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/sales_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_claims.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/business_report.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/spaces/space_categories.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';
import 'package:pesaclarity/src/features/business_insights/application/business_report_providers.dart';
import 'package:pesaclarity/src/features/consulting/application/home_providers.dart';
import 'package:pesaclarity/src/features/consulting/application/invoice_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import '../helpers/lin_biz_helpers.dart';
import 'old_schema.dart';

const _studio = Space(
  id: 'studio',
  name: 'Sample Studio',
  kind: SpaceKind.business,
);

/// The bank account and the 100,000 that landed in it on 20 Nov.
Future<(int, int)> _moneyIn(AppDatabase db) async {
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
  final t = await db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: bank,
          occurredAt: DateTime.utc(2026, 11, 20, 8),
          amountMinor: 10000000,
          direction: TransactionDirection.inflow,
          source: TransactionSource.manual,
          categoryOverrideId: Value(
            await ensureCategory(db, customerPaymentsSeed),
          ),
        ),
      );
  return (bank, t);
}

/// The live allocations on [t]: (kind, amount).
Future<List<(String, int)>> _claims(AppDatabase db, int t) async => [
  for (final r
      in await (db.select(db.moneyAllocations)
            ..where((a) => a.transactionId.equals(t) & a.undoneAt.isNull())
            ..orderBy([(a) => OrderingTerm.asc(a.id)]))
          .get())
    (r.targetKind, r.amountMinor),
];

void main() {
  test('one client payment is counted once across Consulting, Books, Home '
      'and Insights', () async {
    final db = await businessDb();
    final (bank, t) = await _moneyIn(db);
    final invoice = await issueKesInvoice(db);
    await ConsultingBillingRepository(db).recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 10000000,
      transactionId: t,
    );
    // The one claim on the 100,000: the invoice payment.
    expect(await _claims(db, t), [('invoice_payment', 10000000)]);
    expect(await transactionClaims(db, only: t), {t: 10000000});

    final c = linContainer(
      db,
      extra: [activeSpaceProvider.overrideWithValue(_studio)],
    );
    final keep = c.listen(spaceSummaryProvider.future, (_, _) {});
    addTearDown(keep.close);
    // Consulting: received 100,000 this month; the invoice owes nothing.
    final home = await c.read(consultingHomeProvider.future);
    expect(home.received, {'KES': 10000000});
    final row = (await c.read(invoiceRowsProvider(null).future))
        .singleWhere((r) => r.id == invoice);
    expect(row.outstandingMinor, 0);
    // Books: the bank once, Owed to you settled, nothing left to match.
    final books = await c.read(booksProvider.future);
    expect(books.balanceOf(BookAccount.money(bank), currency: 'KES'), 10000000);
    expect(books.balanceOf(BookAccount.owedToYou, currency: 'KES'), 0);
    expect(
      books.balanceOf(
        const BookAccount.fixed(BookAccountKind.paymentsToMatch),
        currency: 'KES',
      ),
      0,
    );
    // Home and Insights: the fees once, 100,000 profit in November.
    final pnl = await c.read(
      businessProfitProvider(ReportPeriod.thisMonth(linToday)).future,
    );
    expect(pnl.profitMinor, 10000000);
    expect((await keep.read())!.figureMinor, 10000000);
  });

  test('a second claim on money already claimed is not allocated; it still '
      'counts from its own row and the next one is refused', () async {
    final db = await businessDb();
    final (_, t) = await _moneyIn(db);
    final sales = DriftSalesRepository(db);
    await sales.recordPaid(
      at: DateTime.utc(2026, 11, 20, 8),
      method: SalePaymentMethod.mpesa,
      amountMinor: 10000000,
      transactionId: t,
      salesCategoryId: await sales.salesCategoryId(),
    );
    expect(await _claims(db, t), [('sale_payment', 10000000)]);
    // An older double claim, written past the checks (DB-3): a receipt
    // outside an invoice on the same money.
    final client = await ConsultingBillingRepository(db)
        .addClient(name: 'Example Client', defaultCurrency: 'KES', at: linNow);
    await db
        .into(db.clientReceipts)
        .insert(
          ClientReceiptsCompanion.insert(
            clientId: client,
            receivedOn: 20261120,
            amountMinor: 10000000,
            currency: 'KES',
            transactionId: Value(t),
            createdAt: linNow,
          ),
        );
    expect(await _claims(db, t), [('sale_payment', 10000000)]);
    // As before version 103: 100,000 by the sale and 100,000 by the
    // receipt, so nothing more fits.
    expect(await transactionClaims(db, only: t), {t: 20000000});
    final invoice = await issueKesInvoice(db);
    await expectLater(
      ConsultingBillingRepository(db).recordPayment(
        invoice,
        on: CalendarDate(2026, 11, 20),
        at: linNow,
        paidMinor: 10000000,
        transactionId: t,
      ),
      throwsA(anything),
    );
  });

  test('a reversed invoice payment lets go of its claim; an invoice '
      'payment written with no kind is a payment', () async {
    final db = await businessDb();
    final (_, t) = await _moneyIn(db);
    final invoice = await issueKesInvoice(db);
    final repo = ConsultingBillingRepository(db);
    await repo.recordPayment(
      invoice,
      on: CalendarDate(2026, 11, 20),
      at: linNow,
      paidMinor: 10000000,
      transactionId: t,
    );
    final paid = await (db.select(
      db.invoicePayments,
    )..where((p) => p.transactionId.equals(t))).getSingle();
    expect(paid.kind, 'payment');
    await db.customStatement(
      'INSERT INTO invoice_payments (invoice_id, transaction_id, paid_on, '
      'applied_minor, invoiced_minor, arrived_minor, received_minor, '
      'received_currency, bank_rate_micros, reference_rate_micros, '
      'created_at, reverses_id, reason) SELECT invoice_id, transaction_id, '
      'paid_on, applied_minor, invoiced_minor, arrived_minor, '
      'received_minor, received_currency, bank_rate_micros, '
      "reference_rate_micros, created_at, id, 'Bounced' FROM "
      'invoice_payments WHERE id = ?',
      [paid.id],
    );
    expect(await _claims(db, t), isEmpty);
    expect(await transactionClaims(db, only: t), isEmpty);
    final reversal = await (db.select(
      db.invoicePayments,
    )..where((p) => p.reversesId.equals(paid.id))).getSingle();
    expect(reversal.kind, 'payment');
    await expectLater(
      db.customStatement('UPDATE invoice_payments SET kind = NULL'),
      throwsA(anything),
    );
  });

  group('the version 103 step', () {
    late Directory dir;
    late File file;
    late int t;
    late int invoice;
    late Object before;

    Future<Object> figures(AppDatabase db) async {
      await JournalRepository(db).sync();
      final allocations = await db
          .customSelect(
            'SELECT event_key, transaction_id, target_kind, target_id, '
            'amount_minor, currency FROM money_allocations WHERE undone_at '
            'IS NULL ORDER BY target_kind, target_id',
          )
          .get();
      final account = await ConsultingBillingRepository(db).account(invoice);
      return (
        [for (final r in allocations) r.data.values.join(' ')],
        await transactionClaims(db),
        account.outstandingMinorOn(linToday),
        await ConsultingBillingRepository(db).receivedBetween(
          CalendarDate(2026, 11, 1),
          CalendarDate(2026, 11, 30),
        ),
        await JournalRepository(db).balances(),
      ).toString();
    }

    setUp(() async {
      dir = Directory.systemTemp.createTempSync('v103_d3');
      file = File('${dir.path}/space.sqlite');
      final db = AppDatabase(NativeDatabase(file));
      await db.becomeSpace(SpaceKind.business);
      final (_, money) = await _moneyIn(db);
      t = money;
      invoice = await issueKesInvoice(db);
      await ConsultingBillingRepository(db).recordPayment(
        invoice,
        on: CalendarDate(2026, 11, 20),
        at: linNow,
        paidMinor: 6000000,
        transactionId: t,
      );
      final sales = DriftSalesRepository(db);
      await sales.recordPaid(
        at: DateTime.utc(2026, 11, 20, 8),
        method: SalePaymentMethod.mpesa,
        amountMinor: 4000000,
        transactionId: t,
        salesCategoryId: await sales.salesCategoryId(),
      );
      before = await figures(db);
      // As version 102 left it: no allocations, and an older payment with
      // no kind (read as a payment).
      await takeBack(db, 102);
      await db.customStatement('UPDATE invoice_payments SET kind = NULL');
      await db.close();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('a version-102 file replays to the same claims and figures '
        '(expected difference: none)', () async {
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await figures(db), before);
      expect((await db.select(db.invoicePayments).get()).map((p) => p.kind), [
        'payment',
      ]);
    });

    test('running the step again changes nothing (idempotent)', () async {
      var db = AppDatabase(NativeDatabase(file));
      final first = await db.select(db.moneyAllocations).get();
      await db.customStatement('PRAGMA user_version = 102');
      await db.close();
      db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await db.select(db.moneyAllocations).get(), first);
      expect(await figures(db), before);
    });

    test('a step that fails part way leaves the file at version 102; a run '
        'after succeeds', () async {
      final s = raw.sqlite3.open(file.path);
      s.execute(
        'CREATE TRIGGER fail_once BEFORE INSERT ON money_allocations WHEN '
        "NEW.target_kind = 'sale_payment' BEGIN SELECT RAISE(ABORT, "
        "'injected'); END",
      );
      s.close();
      final failed = AppDatabase(NativeDatabase(file));
      await expectLater(
        failed.customSelect('SELECT 1').get(),
        throwsA(anything),
      );
      await failed.close();
      final check = raw.sqlite3.open(file.path);
      expect(check.select('PRAGMA user_version').first.values.first, 102);
      expect(
        check.select('SELECT count(*) AS n FROM money_allocations').first['n'],
        0,
      );
      expect(
        check
            .select(
              'SELECT count(*) AS n FROM invoice_payments WHERE kind IS NULL',
            )
            .first['n'],
        1,
      );
      check.execute('DROP TRIGGER fail_once');
      check.close();
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await figures(db), before);
    });
  });
}
