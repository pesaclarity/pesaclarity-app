import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/ledger_controls_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';
import 'books_adjustments_fixture.dart';

// Release gate §2: a closed month is never written into, whichever path
// changes the records behind it. October is closed; each path then makes
// an October-dated change. October's balances stay exactly as closed, no
// entry dated in October is recorded after the close, and the change
// lands in the open period (post-forward, owner policy 2026-12-14).
// Synthetic data only.
void main() {
  group('transactions and consulting', _consultingPaths);
  group('books adjustments', _adjustmentPaths);
}

void _consultingPaths() {
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late JournalRepository journal;
  late int bank;
  late int spend;
  late int invoiceId;
  late int clientId;
  final at = DateTime.utc(2026, 11, 1, 9);
  final now = DateTime.utc(2026, 12, 2, 9);
  final endOfOctober = DateTime.utc(2026, 11);
  final october = CalendarDate(2026, 10, 31);
  late Map<Object, int> closed;
  late int lastBeforeClose;

  Future<int> tx(int minor, TransactionDirection d, {int day = 10}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: bank,
          occurredAt: DateTime.utc(2026, 10, day, 9),
          amountMinor: minor,
          direction: d,
          source: TransactionSource.manual,
        ),
      );

  setUp(() async {
    db = openTestDatabase();
    await db.becomeSpace(SpaceKind.business);
    repo = ConsultingBillingRepository(db);
    journal = JournalRepository(db, clock: () => now);
    bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 9),
          ),
        );
    await tx(1000000, TransactionDirection.inflow, day: 1);
    spend = await tx(250000, TransactionDirection.outflow);
    clientId = await repo.addClient(
      name: 'Northwind Sample',
      defaultCurrency: 'EUR',
      at: at,
    );
    await repo.addDayRate(
      clientId: clientId,
      amountMinor: 100000,
      currency: 'EUR',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    await repo.logTime(
      clientId: clientId,
      date: CalendarDate(2026, 10, 2),
      minutes: 480,
      task: 'Advisory',
      at: at,
    );
    invoiceId = await repo.draftForPeriod(
      clientId: clientId,
      from: CalendarDate(2026, 10, 1),
      to: october,
      requestId: 'oct',
      at: at,
      reference: 'KES',
    );
    await repo.confirmRates(
      invoiceId,
      fees: RateChoice(
        from: 'EUR',
        to: 'KES',
        rateMicros: 147340000,
        source: RateSource.manual,
        effectiveFrom: october,
      ),
      at: at,
    );
    await repo.issue(invoiceId, on: october);
    await journal.rebuild();
    final b = await journal.balances(at: endOfOctober);
    closed = {for (final MapEntry(:key, :value) in b.entries) key: value};
    lastBeforeClose = (await db.select(db.journalEntries).get()).fold(
      0,
      (m, j) => j.id > m ? j.id : m,
    );
    await LedgerControlsRepository(db)
        .closePeriod('2026-10', totals: const {}, at: now);
  });
  tearDown(() => db.close());

  Future<void> octoberUntouched() async {
    await journal.sync();
    await journal.rebuild();
    expect(await journal.unbalanced(), isEmpty);
    final b = await journal.balances(at: endOfOctober);
    expect(
      {
        for (final MapEntry(:key, :value) in b.entries)
          if (value != 0) key: value,
      },
      {
        for (final MapEntry(:key, :value) in closed.entries)
          if (value != 0) key: value,
      },
    );
    final late =
        await (db.select(db.journalEntries)..where(
              (j) =>
                  j.occurredAt.isSmallerThanValue(endOfOctober) &
                  j.id.isBiggerThanValue(lastBeforeClose),
            ))
            .get();
    expect(late, isEmpty, reason: 'nothing dated October after the close');
  }

  /// Something posted after the close, in the open period.
  Future<void> postedForward({bool fromOctober = true}) async {
    final forward =
        await (db.select(db.journalEntries)..where(
              (j) =>
                  j.occurredAt.isBiggerOrEqualValue(endOfOctober) &
                  j.id.isBiggerThanValue(lastBeforeClose),
            ))
            .get();
    expect(forward, isNotEmpty);
    if (fromOctober) {
      expect(forward.any((j) => j.reason != null), isTrue);
    }
  }

  final paths = <String, Future<void> Function()>{
    'transaction added': () => tx(5000, TransactionDirection.outflow),
    'transaction edited': () =>
        (db.update(db.transactions)..where((t) => t.id.equals(spend))).write(
          const TransactionsCompanion(amountMinor: Value(300000)),
        ),
    'transaction deleted': () =>
        (db.delete(db.transactions)..where((t) => t.id.equals(spend))).go(),
    'invoice payment': () => repo.recordPayment(
      invoiceId,
      on: october,
      at: now,
      paidMinor: 100000,
      receivedMinor: 15000000,
      receivedCurrency: 'KES',
    ),
    'payment reversal': () async {
      await repo.recordPayment(
        invoiceId,
        on: CalendarDate(2026, 12, 1),
        at: now,
        paidMinor: 50000,
        receivedMinor: 7500000,
        receivedCurrency: 'KES',
      );
      await journal.sync();
      // A reversal cannot predate its payment: dated the same open day.
      final p = (await repo.paymentsOf(invoiceId)).single;
      await repo.reverseAllocation(
        p.id,
        on: CalendarDate(2026, 12, 1),
        reason: 'Mistake',
        at: now,
      );
    },
    'write-off': () =>
        repo.forfeit(invoiceId, on: october, reason: 'Gone', at: now),
    'client credit': () => repo.recordUnappliedReceipt(
      clientId,
      amountMinor: 100000,
      currency: 'KES',
      on: october,
      at: now,
    ),
    'new invoice dated October': () async {
      await repo.logTime(
        clientId: clientId,
        date: CalendarDate(2026, 10, 20),
        minutes: 480,
        task: 'Advisory',
        at: now,
      );
      final id = await repo.draftForPeriod(
        clientId: clientId,
        from: CalendarDate(2026, 10, 1),
        to: october,
        requestId: 'oct-2',
        at: now,
        reference: 'KES',
      );
      await repo.confirmRates(
        id,
        fees: RateChoice(
          from: 'EUR',
          to: 'KES',
          rateMicros: 147340000,
          source: RateSource.manual,
          effectiveFrom: october,
        ),
        at: now,
      );
      await repo.issue(id, on: october);
    },
    'supplier payment linked': () async {
      final e = await repo.addExpense(
        clientId: clientId,
        supplier: 'Supplier A',
        spentOn: CalendarDate(2026, 10, 10),
        amountMinor: 250000,
        currency: 'KES',
        at: now,
      );
      await repo.setExpenseBasis(e, 'on_behalf');
      await repo.linkExpensePayment(e, transactionId: spend);
    },
  };

  for (final MapEntry(key: name, value: change) in paths.entries) {
    test('closed October: $name', () async {
      await change();
      await octoberUntouched();
      await postedForward(fromOctober: name != 'payment reversal');
    });
  }
}

// The kinds of record the journal posts besides transactions and
// consulting (credit sales, credit purchases, stock, withheld tax, loan
// interest adjustments, stock bought to sell, interest paid by hand, owed
// before the records; a supplier owed before is dated at the books' start,
// never in a closed month here): each added, edited and deleted inside closed
// October. October's books stay exactly as closed; the change lands in the
// open period with a reason naming October and the original date; the
// statements still tie.
void _adjustmentPaths() {
  late AppDatabase db;
  late JournalRepository journal;
  late AdjustmentSeed seed;
  late int bank;
  late Map<String, int> seeded;
  late Map<BookAccount, int> octoberClosed;
  late Map<BookAccount, int> openBefore;
  late int lastBeforeClose;
  final now = DateTime.utc(2026, 12, 2, 9);
  final endOfOctober = DateTime.utc(2026, 11);
  final inOctober = DateTime.utc(2026, 10, 14, 9);
  final afterNow = DateTime.utc(2026, 12, 3);

  Future<Books> books() async => booksOf(await journal.entries(live: true));

  Map<BookAccount, int> moved(Books b, DateTime from, DateTime to) => {
    for (final a in b.trialBalance(currency: 'KES').keys)
      if (b.balanceOf(a, currency: 'KES', from: from, to: to) case final v
          when v != 0)
        a: v,
  };

  setUp(() async {
    db = openTestDatabase();
    await db.becomeSpace(SpaceKind.business);
    journal = JournalRepository(db, clock: () => now);
    seed = AdjustmentSeed(db);
    bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 9),
          ),
        );
    seeded = {
      'credit sale': await seed.creditSale(inOctober, 230000),
      'credit purchase': await seed.creditPurchase(inOctober, 87000),
      'stock': await seed.stockMove(inOctober, 4500),
      'withheld tax': await seed.withheld(inOctober, 11500),
      'interest adjustment': await seed.interest(inOctober, 25000),
      'stock bought to sell': await seed.restock(inOctober, 64000, bank),
      'interest paid by hand': await seed.handInterest(inOctober, 4200),
      'owed before the records': await seed.owedToYouBefore(inOctober, 56000),
    };
    await journal.rebuild();
    final b = await books();
    octoberClosed = moved(b, DateTime.utc(2026, 10), endOfOctober);
    openBefore = moved(b, endOfOctober, afterNow);
    expect(octoberClosed, isNotEmpty);
    lastBeforeClose = (await db.select(db.journalEntries).get()).fold(
      0,
      (m, j) => j.id > m ? j.id : m,
    );
    await LedgerControlsRepository(db)
        .closePeriod('2026-10', totals: const {}, at: now);
  });
  tearDown(() => db.close());

  // Each kind: the account its amount shows on (normal direction), how to
  // add one, how to change the seeded one's amount, how to delete it.
  final kinds =
      <
        String,
        ({
          BookAccount account,
          Future<void> Function(int minor) add,
          Future<void> Function(int id, int minor) edit,
          Future<void> Function(int id) delete,
          int seededMinor,
          int sign,
        })
      >{
        'credit sale': (
          account: BookAccount.owedToYou,
          add: (m) => seed.creditSale(inOctober, m),
          edit: (id, m) =>
              (db.update(db.salePayments)..where((r) => r.id.equals(id))).write(
                SalePaymentsCompanion(amountMinor: Value(m)),
              ),
          // The credit goes with its sale: otherwise what the customer owes
          // stays, as owed from before the records.
          delete: (id) async {
            final p = await (db.select(
              db.salePayments,
            )..where((r) => r.id.equals(id))).getSingle();
            await (db.delete(
              db.salePayments,
            )..where((r) => r.id.equals(id))).go();
            await (db.delete(
              db.lentLoans,
            )..where((r) => r.id.equals(p.lentLoanId!))).go();
          },
          seededMinor: 230000,
          sign: 1,
        ),
        'credit purchase': (
          account: BookAccount.owedToSuppliers,
          add: (m) => seed.creditPurchase(inOctober, m),
          edit: (id, m) =>
              (db.update(db.quickRecords)..where((r) => r.id.equals(id))).write(
                QuickRecordsCompanion(amountMinor: Value(m)),
              ),
          delete: (id) =>
              (db.delete(db.quickRecords)..where((r) => r.id.equals(id))).go(),
          seededMinor: 87000,
          sign: 1,
        ),
        'stock': (
          account: BookAccount.stock,
          add: (m) => seed.stockMove(inOctober, m),
          edit: (id, m) =>
              (db.update(db.stockMoves)..where((r) => r.id.equals(id))).write(
                StockMovesCompanion(costMinor: Value(m)),
              ),
          delete: (id) =>
              (db.delete(db.stockMoves)..where((r) => r.id.equals(id))).go(),
          seededMinor: 4500,
          // A count that found less: stock goes down.
          sign: -1,
        ),
        'withheld tax': (
          // Owner decision (23 Dec 2026, DB-31): new withholding posts as a
          // Withholding tax credit, an asset, not as a tax expense.
          account: const BookAccount.fixed(
            BookAccountKind.withholdingTaxCredit,
          ),
          add: (m) => seed.withheld(inOctober, m),
          edit: (id, m) =>
              (db.update(db.withheldTaxes)..where((r) => r.id.equals(id)))
                  .write(WithheldTaxesCompanion(amountMinor: Value(m))),
          delete: (id) =>
              (db.delete(db.withheldTaxes)..where((r) => r.id.equals(id))).go(),
          seededMinor: 11500,
          sign: 1,
        ),
        'interest adjustment': (
          account: BookAccount.borrowed,
          add: (m) => seed.interest(inOctober, m),
          edit: (id, m) =>
              (db.update(
                db.debtInterestAdjustments,
              )..where((r) => r.id.equals(id))).write(
                DebtInterestAdjustmentsCompanion(amountMinor: Value(m)),
              ),
          delete: (id) => (db.delete(
            db.debtInterestAdjustments,
          )..where((r) => r.id.equals(id))).go(),
          seededMinor: 25000,
          sign: 1,
        ),
        'stock bought to sell': (
          account: BookAccount.stock,
          add: (m) => seed.restock(inOctober, m, bank),
          edit: (id, m) =>
              (db.update(db.transactions)..where((r) => r.id.equals(id))).write(
                TransactionsCompanion(amountMinor: Value(m)),
              ),
          delete: (id) =>
              (db.delete(db.transactions)..where((r) => r.id.equals(id))).go(),
          seededMinor: 64000,
          sign: 1,
        ),
        'interest paid by hand': (
          account: BookAccount.openingBalances,
          add: (m) => seed.handInterest(inOctober, m),
          edit: (id, m) =>
              (db.update(db.loanPayments)..where((r) => r.id.equals(id))).write(
                LoanPaymentsCompanion(interestPartMinor: Value(m)),
              ),
          delete: (id) =>
              (db.delete(db.loanPayments)..where((r) => r.id.equals(id))).go(),
          seededMinor: 4200,
          sign: 1,
        ),
        'owed before the records': (
          account: BookAccount.owedToYou,
          add: (m) => seed.owedToYouBefore(inOctober, m),
          edit: (id, m) =>
              (db.update(db.lentLoans)..where((r) => r.id.equals(id))).write(
                LentLoansCompanion(amountMinor: Value(m)),
              ),
          delete: (id) =>
              (db.delete(db.lentLoans)..where((r) => r.id.equals(id))).go(),
          seededMinor: 56000,
          sign: 1,
        ),
      };

  for (final MapEntry(key: name, value: k) in kinds.entries) {
    final changes = <String, (Future<void> Function(), int)>{
      'added': (() => k.add(7000), k.sign * 7000),
      'edited': (
        () => k.edit(seeded[name]!, k.seededMinor + 3000),
        k.sign * 3000,
      ),
      'deleted': (() => k.delete(seeded[name]!), -k.sign * k.seededMinor),
    };
    for (final MapEntry(key: how, value: (change, delta)) in changes.entries) {
      test('closed October: $name $how', () async {
        await change();
        await journal.sync();
        await journal.rebuild();
        expect(await journal.unbalanced(), isEmpty);
        final b = await books();
        expect(b.unbalanced, isEmpty);
        // October reads exactly as closed.
        expect(moved(b, DateTime.utc(2026, 10), endOfOctober), octoberClosed);
        final late =
            await (db.select(db.journalEntries)..where(
                  (j) =>
                      j.occurredAt.isSmallerThanValue(endOfOctober) &
                      j.id.isBiggerThanValue(lastBeforeClose),
                ))
                .get();
        expect(late, isEmpty, reason: 'nothing dated October after the close');
        // The change lands in the open period, on its account.
        final open = moved(b, endOfOctober, afterNow);
        expect((open[k.account] ?? 0) - (openBefore[k.account] ?? 0), delta);
        final forward = await (db.select(
          db.journalEntries,
        )..where((j) => j.id.isBiggerThanValue(lastBeforeClose))).get();
        expect(forward, isNotEmpty);
        for (final j in forward) {
          expect(j.occurredAt.isBefore(endOfOctober), isFalse);
          expect(j.reason, startsWith('Correction to 2026-10 (closed)'));
          expect(j.reason, contains('[at 2026-10-14T09:00:00.000Z]'));
        }
        // The statements tie: debits equal credits across every account.
        final tb = b.trialBalance(currency: 'KES', to: afterNow);
        expect(tb.values.fold(0, (s, v) => s + v), 0);
        // Posting again adds nothing.
        expect((await journal.rebuild()).changed, isFalse);
      });
    }
  }
}
