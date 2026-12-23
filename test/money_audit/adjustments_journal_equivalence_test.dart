import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/books_adjustments_journal.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/domain/books/adjustment_postings.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/business_report.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';
import 'books_adjustments_fixture.dart';

// Existing data (doc 18 follow-up, owner approvals 2026-12-15): credit
// sales, credit purchases, stock, withheld tax, interest adjustments,
// stock bought to sell, interest paid by hand and what was owed before
// the records moved from read-time additions in `Books.of` into the
// journal. On a rich synthetic business (four months, two currencies,
// every kind of record, a zero-cost stock move, ordinary transactions),
// the books built the old way (stored journal + the old additions) and
// the new way (journal only) agree on every statement line of every open
// month. Rebuilding the journal again posts nothing. Synthetic data only.
void main() {
  late AppDatabase db;
  late JournalRepository journal;
  late Map<int, String> names;
  const converter = CurrencyConverter(base: 'KES', ownRates: {'USD': 0.0077});
  DateTime d(int m, int day, [int h = 10]) => DateTime.utc(2026, m, day, h);

  setUp(() async {
    db = openTestDatabase();
    await db.becomeSpace(SpaceKind.business);
    journal = JournalRepository(db, clock: () => DateTime.utc(2026, 12, 2, 9));
    final bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 8),
          ),
        );
    final seed = AdjustmentSeed(db);
    final sales = await seed.salesCategory();
    final cost = await seed.costCategory();
    for (var m = 8; m <= 11; m++) {
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: bank,
              occurredAt: d(m, 3),
              amountMinor: 4000000 + m * 1000,
              direction: TransactionDirection.inflow,
              source: TransactionSource.manual,
              categoryOverrideId: Value(sales),
            ),
          );
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: bank,
              occurredAt: d(m, 18),
              amountMinor: 120000 + m * 7,
              direction: TransactionDirection.outflow,
              source: TransactionSource.manual,
              categoryOverrideId: Value(cost),
            ),
          );
      await seed.creditSale(d(m, 5), 230000 + m * 11);
      await seed.creditPurchase(d(m, 9), 87000 + m * 13);
      await seed.stockMove(
        d(m, 1),
        500000,
        kind: StockMoveKind.opening,
        quantityMilli: 10000,
        reason: null,
      );
      await seed.stockMove(
        d(m, 20),
        45000,
        kind: StockMoveKind.sold,
        reason: null,
      );
      await seed.stockMove(d(m, 25), 3000 + m);
      await seed.stockMove(
        d(m, 26),
        1200,
        quantityMilli: 500,
        reason: CountReason.miscounted,
      );
      await seed.withheld(d(m, 28), 11500 + m);
      await seed.interest(d(m, 30), 25000 + m * 3);
      await seed.restock(d(m, 7), 310000 + m * 17, bank);
      await seed.handInterest(d(m, 21), 4100 + m);
      await seed.owedToYouBefore(d(m, 2), 56000 + m);
      await seed.owedToSupplierBefore(78000 + m);
    }
    // Stock bought to sell in dollars, from a dollar account.
    final dollars = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Dollar Account',
            type: AccountType.bank,
            currency: const Value('USD'),
            openingDate: DateTime.utc(2026, 8),
          ),
        );
    await seed.restock(d(9, 16), 41250, dollars, currency: 'USD');
    await seed.restock(d(11, 4), 9999, dollars, currency: 'USD');
    // Another currency, a zero-cost count, and a sale at a month's edge.
    await seed.creditSale(d(9, 14), 12500, currency: 'USD');
    await seed.withheld(d(10, 2), 625, currency: 'USD');
    await seed.interest(d(11, 12), 900, currency: 'USD');
    await seed.stockMove(d(10, 12), 0);
    await seed.creditSale(DateTime.utc(2026, 10, 31, 23, 59, 59), 1000);
    names = {
      for (final c in await db.select(db.categories).get()) c.id: c.name,
    };
    // Existing data: this withholding was posted as tax before DB-31, and
    // keeps those postings (owner decision: never rewritten). The app finds
    // the boundary once from the journal it had; here it is noted as the
    // earlier app left it.
    final lastWithheld = (await db.select(db.withheldTaxes).get())
        .map((w) => w.id)
        .reduce((a, b) => a > b ? a : b);
    await DriftAppSettingsRepository(db)
        .writeJson('books.withheldBookedAsTaxThrough', {'id': lastWithheld});
  });
  tearDown(() => db.close());

  test('old and new books agree on every open month and statement '
      'line', () async {
    await journal.rebuild();
    final stored = await journal.entries(converter: converter, live: true);
    final legacy = await legacyAdjustments(db, converter: converter);
    expect(legacy, hasLength(4 * 12 + 7), reason: 'rich data');
    final oldBooks = booksOf([...withoutAdjustments(stored), ...legacy]);
    final newBooks = booksOf(stored);
    expect(newBooks.unbalanced, isEmpty);
    // Each journal entry stands for exactly one old addition.
    expect(
      newBooks.entries.where((e) => adjustmentSources.contains(e.source)),
      hasLength(legacy.where((e) => e.lines.isNotEmpty).length),
    );
    // Dollar stock bought to sell converts as its transaction does, on
    // both ways (USD 412.50 at the converter's rate).
    List<String> restocks(Books b) => [
      for (final e in b.entries)
        if (e.source == JournalSource.restock && e.lines.isNotEmpty)
          '${e.sourceId} ${e.currency} ${e.lines.first.amountMinor}',
    ]..sort();
    expect(restocks(newBooks), restocks(oldBooks));
    expect(restocks(newBooks), contains(endsWith('KES 5357143')));
    var compared = 0;
    for (var m = 8; m <= 12; m++) {
      final period = ReportPeriod(
        CalendarDate(2026, m, 1),
        CalendarDate(m == 12 ? 2027 : 2026, m == 12 ? 1 : m + 1, 1),
        'month $m',
      );
      for (final currency in ['KES', 'USD']) {
        final before = statementLines(oldBooks, period, currency, names);
        final after = statementLines(newBooks, period, currency, names);
        expect(after, before, reason: '$currency month $m');
        compared += before.length;
      }
    }
    expect(compared, greaterThan(100));
  });

  test('rebuilding the journal again adds nothing', () async {
    await journal.rebuild();
    final count = (await db.select(db.journalEntries).get()).length;
    expect((await journal.rebuild()).changed, isFalse);
    expect((await JournalRepository(db).rebuild()).changed, isFalse);
    expect((await journal.sync()).changed, isFalse);
    expect((await db.select(db.journalEntries).get()).length, count);
    // Every adjustment has its identity, once.
    final memos = [
      for (final e in await journal.entries(live: true))
        if (adjustmentSources.contains(e.source)) e.memo,
    ];
    expect(memos.toSet(), hasLength(memos.length));
    expect(memos, contains('creditSale/1/sale/KES'));
  });

  test('an unmarked old database open as a Business space still posts '
      'withheld tax', () async {
    final old = openTestDatabase();
    addTearDown(old.close);
    expect(await old.spaceKind(), SpaceKind.personal, reason: 'never marked');
    await AdjustmentSeed(old).withheld(d(10, 2), 11500);
    final j = JournalRepository(old, clock: () => DateTime.utc(2026, 12, 2));
    // Owner decision (23 Dec 2026, DB-31): withholding never posted before
    // posts as a Withholding tax credit (an asset), not as tax.
    const whtCredit = BookAccount.fixed(BookAccountKind.withholdingTaxCredit);
    Future<(int, int)> posted() async {
      final b = booksOf(await j.entries(live: true));
      return (
        b.balanceOf(whtCredit, currency: 'KES'),
        b.balanceOf(BookAccount.tax, currency: 'KES'),
      );
    }

    await BooksAdjustmentsJournal.noteActiveSpace(old, SpaceKind.business);
    expect(await posted(), (11500, 0));
    // Marked later: still posted, once.
    await old.becomeSpace(SpaceKind.business);
    expect(await posted(), (11500, 0));
  });
}
