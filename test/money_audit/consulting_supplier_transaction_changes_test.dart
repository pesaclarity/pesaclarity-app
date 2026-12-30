import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/consulting_journal.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/consulting/billing/books_posting.dart';
import 'package:pesaclarity/src/domain/ledger/delete_impact.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

// Owner review at 827a676, item 2: the supplier side of an on-behalf
// reimbursement reads the linked transaction's date, rate, amount and
// whether it is still there. Changing any of them must repost the
// consulting journal and change the Books, through the same
// JournalRepository.sync the app runs. Synthetic data only.
void main() {
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late JournalRepository journal;
  late int paid;
  late int expense;
  final at = DateTime.utc(2026, 11, 1, 9);
  const recoverable = BookAccount.fixed(BookAccountKind.recoverableFromClients);

  setUp(() async {
    db = openTestDatabase();
    await db.becomeSpace(SpaceKind.business);
    repo = ConsultingBillingRepository(db);
    journal = JournalRepository(db, clock: () => DateTime.utc(2026, 12, 2));
    final usd = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample USD card',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 10),
            currency: const Value('USD'),
          ),
        );
    final client = await repo.addClient(
      name: 'Northwind Sample',
      defaultCurrency: 'USD',
      at: at,
    );
    // USD 100.00 paid; one KES bought USD 0.008 (KES 125.00 per USD).
    paid = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: usd,
            occurredAt: DateTime.utc(2026, 10, 6, 8),
            amountMinor: 10000,
            currency: const Value('USD'),
            direction: TransactionDirection.outflow,
            source: TransactionSource.manual,
            fxRateMicros: const Value(8000),
            fxRateCurrency: const Value('KES'),
          ),
        );
    expense = await repo.addExpense(
      clientId: client,
      supplier: 'Supplier A',
      spentOn: CalendarDate(2026, 10, 6),
      amountMinor: 10000,
      currency: 'USD',
      at: at,
    );
    await repo.approveExpense(expense, amountMinor: 10000, currency: 'USD');
    await repo.setExpenseBasis(expense, 'on_behalf');
    await repo.linkExpensePayment(expense, transactionId: paid);
    await journal.sync();
  });
  tearDown(() => db.close());

  /// The live (not reversed, not reversing) supplier entries.
  Future<List<JournalEntryRow>> live() async {
    final all = await db.select(db.journalEntries).get();
    final reversed = {for (final e in all) ?e.reverses};
    return [
      for (final e in all)
        if (e.reverses == null &&
            !reversed.contains(e.id) &&
            (e.memo ?? '').contains('expense'))
          e,
    ];
  }

  /// Recoverable from clients in KES as the live postings value it: each
  /// USD posting times its rate.
  Future<int> recoverableKes() async {
    final ids = {for (final e in await live()) e.id};
    var sum = 0;
    for (final p in await db.select(db.postings).get()) {
      if (ids.contains(p.entryId) && p.account == recoverable.key) {
        sum += p.currency == 'KES'
            ? p.amountMinor
            : (p.amountMinor * p.rateMicros! / 1000000).round();
      }
    }
    return sum;
  }

  Future<void> change(TransactionsCompanion c) async {
    await (db.update(
      db.transactions,
    )..where((t) => t.id.equals(paid))).write(c);
    await journal.sync();
  }

  test('posted at first: USD 100.00 at KES 125.00 is KES 12,500.00', () async {
    final books = await ConsultingJournal(db).supplierBooks();
    expect(books.gaps, isEmpty);
    expect(books.balances()[(ConsultingBook.recoverableFromClients, 'USD')], (
      10000,
      1250000,
    ));
    expect(await live(), isNotEmpty);
    expect(await journal.unbalanced(), isEmpty);
  });

  test('a changed date moves the journal entry', () async {
    final before = (await live()).map((e) => e.occurredAt).toSet();
    await change(
      TransactionsCompanion(occurredAt: Value(DateTime.utc(2026, 10, 20, 8))),
    );
    final now = (await live()).map((e) => e.occurredAt).toSet();
    expect(now, isNot(before));
    expect(
      (await ConsultingJournal(db).supplierBooks()).postings.single.day,
      dayKey(CalendarDate(2026, 10, 20)),
    );
    expect(await journal.unbalanced(), isEmpty);
  });

  test('a changed rate changes the KES value in Books and journal', () async {
    final before = await recoverableKes();
    // One KES now buys USD 0.0064 (KES 156.25 per USD): KES 15,625.00.
    await change(const TransactionsCompanion(fxRateMicros: Value(6400)));
    final books = await ConsultingJournal(db).supplierBooks();
    expect(books.balances()[(ConsultingBook.recoverableFromClients, 'USD')], (
      10000,
      1562500,
    ));
    expect(await recoverableKes(), isNot(before));
    expect(await journal.unbalanced(), isEmpty);
  });

  test('a payment edited below the expense is a gap and is no longer '
      'posted', () async {
    await change(const TransactionsCompanion(amountMinor: Value(5000)));
    final books = await ConsultingJournal(db).supplierBooks();
    expect(books.postings, isEmpty);
    expect(books.gaps.single.source, 'expense:$expense');
    expect(await live(), isEmpty);
    final gaps = await ConsultingJournal(db).gaps();
    expect(gaps.single.gap.reason, contains('less than'));
    expect(await journal.unbalanced(), isEmpty);
  });

  // Changed for decision D-16 (Phase 2): the app now refuses to delete a
  // payment an expense is linked to, so the payment is taken away as an
  // older app or a restore could leave it; the books still name the gap.
  test('a linked payment is refused for delete; gone anyway, it is a gap '
      'and its entry is reversed', () async {
    final edits = TransactionEdits(db, DriftTransactionsRepository(db));
    await expectLater(edits.delete(paid), throwsA(isA<DeleteRefused>()));
    await (db.delete(db.transactions)..where((t) => t.id.equals(paid))).go();
    await journal.sync();
    final books = await ConsultingJournal(db).supplierBooks();
    expect(books.postings, isEmpty);
    expect(books.gaps.single.reason, contains('not in your records'));
    expect(await live(), isEmpty);
    expect(await journal.unbalanced(), isEmpty);
  });

  test('each change alters the consulting fingerprint', () async {
    final books = ConsultingJournal(db);
    var last = await books.signature();
    for (final c in [
      TransactionsCompanion(occurredAt: Value(DateTime.utc(2026, 10, 7))),
      const TransactionsCompanion(fxRateMicros: Value(7000)),
      const TransactionsCompanion(amountMinor: Value(12000)),
    ]) {
      await (db.update(
        db.transactions,
      )..where((t) => t.id.equals(paid))).write(c);
      final now = await books.signature();
      expect(now, isNot(last));
      last = now;
    }
    await (db.delete(db.transactions)..where((t) => t.id.equals(paid))).go();
    expect(await books.signature(), isNot(last));
  });

  // Owner review item 3: the rate is applied exactly; a zero, negative or
  // extreme rate is a gap, never a division by zero or a guessed figure.
  for (final (rate, why) in [
    (0, 'not usable'),
    (-8000, 'not usable'),
    (1, 'too large'),
  ]) {
    test('a rate of $rate millionths on the payment is a gap', () async {
      // A huge amount so that the smallest rate overflows 64 bits.
      await (db.update(db.transactions)..where((t) => t.id.equals(paid))).write(
        TransactionsCompanion(fxRateMicros: Value(rate)),
      );
      if (rate == 1) {
        await db.customStatement(
          'UPDATE reimbursable_expenses SET amount_minor = 9000000000000000',
        );
        await db.customStatement(
          'UPDATE transactions SET amount_minor = 9000000000000000',
        );
      }
      await journal.sync();
      final books = await ConsultingJournal(db).supplierBooks();
      expect(books.postings, isEmpty);
      expect(books.gaps.single.reason, contains(why));
      expect(await live(), isEmpty);
      expect(await journal.unbalanced(), isEmpty);
    });
  }

  test('an extreme but valid rate converts exactly, with no float '
      'inverse', () async {
    // One KES bought USD 0.000007 (KES 142,857.142857... per USD):
    // USD 100.00 = 10000 x 1e6 / 7 cents = KES 14,285,714.29 exactly.
    await change(const TransactionsCompanion(fxRateMicros: Value(7)));
    final books = await ConsultingJournal(db).supplierBooks();
    expect(books.gaps, isEmpty);
    expect(books.balances()[(ConsultingBook.recoverableFromClients, 'USD')], (
      10000,
      1428571429,
    ));
  });
}
