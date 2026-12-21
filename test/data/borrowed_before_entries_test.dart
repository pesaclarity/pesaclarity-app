// Audit D16 in the stored journal: Borrowed owed from before the records
// is one entry per currency, read across every account, kept from one
// sync to the next and reversed once a loan in another account explains
// the repayment. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  Future<int> account(AppDatabase db, String name, AccountType type) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          openingBalanceMinor: const Value(0),
          openingDate: DateTime.utc(2026, 10),
        ),
      );

  Future<List<JournalEntryRow>> live(AppDatabase db) async {
    final all = await db.select(db.journalEntries).get();
    final reversed = {for (final e in all) ?e.reverses};
    return [
      for (final e in all)
        if (e.reverses == null &&
            !reversed.contains(e.id) &&
            e.sourceKind == JournalSource.borrowedBefore)
          e,
    ];
  }

  test('a repayment from before the records is an opening, until a loan in '
      'another account explains it', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    final journal = JournalRepository(db, clock: () => eat(2026, 12, 1));
    final mpesa = await account(db, 'M-Pesa', AccountType.mpesa);
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: eat(2026, 10, 5),
            amountMinor: kes(10000),
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.loanRepayment),
            source: TransactionSource.sms,
          ),
        );
    await journal.sync();

    expect([for (final e in await live(db)) e.memo], ['borrowed-before/KES']);
    var books = await journal.read();
    expect(books.balanceOf(BookAccount.borrowed, currency: 'KES'), 0);

    // Nothing changed: nothing posted or reversed.
    final again = await journal.rebuild();
    expect((again.posted, again.reversed), (0, 0));

    // A loan of 20,000 into the bank before the repayment: only the bank
    // is posted again, and the opening goes.
    final bank = await account(db, 'Bank', AccountType.bank);
    final loans = (await (db.select(
      db.categories,
    )..where((c) => c.key.equals('loan_repayment'))).getSingle()).id;
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: bank,
            occurredAt: eat(2026, 10, 2),
            amountMinor: kes(20000),
            direction: TransactionDirection.inflow,
            kind: const Value(TransactionKind.bank),
            categoryOverrideId: Value(loans),
            source: TransactionSource.sms,
          ),
        );
    await journal.sync();

    expect(await live(db), isEmpty);
    books = await journal.read();
    expect(books.balanceOf(BookAccount.borrowed, currency: 'KES'), kes(10000));
    // Reversed, never deleted.
    expect(
      (await db.select(db.journalEntries).get()).where(
        (e) => e.sourceKind == JournalSource.borrowedBefore,
      ),
      hasLength(2),
    );
  });
}
