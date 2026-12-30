// Phase 1, batch E: Edit, Delete, Undo and Restore on a transaction in a
// closed month post forward (owner policy 2026-12-14). The closed month's
// totals stay exactly as closed; the change lands today as a correction
// whose reason names the closed month. Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/ledger_controls_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/ledger/transaction_changes.dart';

import '../helpers/test_app.dart';

void main() {
  final now = DateTime.utc(2026, 12, 14, 9);
  final endOfOctober = DateTime.utc(2026, 11);
  late AppDatabase db;
  late JournalRepository journal;
  late TransactionEdits edits;
  late BookAccount money;
  late int bank;
  late int spend;
  late Map<(BookAccount, String), int> closed;

  Future<int?> today() async {
    await journal.rebuild();
    return (await journal.balances())[(money, 'KES')];
  }

  Future<void> octoberAsClosed() async {
    expect(await journal.balances(at: endOfOctober), closed);
    expect(await journal.unbalanced(), isEmpty);
    final forwarded = await (db.select(
      db.journalEntries,
    )..where((j) => j.reason.isNotNull())).get();
    expect(forwarded, isNotEmpty);
    for (final f in forwarded) {
      expect(f.occurredAt.isAtSameMomentAs(now), isTrue);
      expect(f.reason, startsWith('Correction to 2026-10 (closed): '));
    }
  }

  setUp(() async {
    db = openTestDatabase();
    addTearDown(db.close);
    journal = JournalRepository(db, clock: () => now);
    final transactions = DriftTransactionsRepository(db);
    edits = TransactionEdits(db, transactions, clock: () => now);
    bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 9),
          ),
        );
    money = BookAccount.money(bank);
    spend = await transactions.add(
      TransactionsCompanion.insert(
        accountId: bank,
        occurredAt: DateTime.utc(2026, 10, 10, 9),
        amountMinor: 250000,
        direction: TransactionDirection.outflow,
        source: TransactionSource.manual,
      ),
    );
    await transactions.add(
      TransactionsCompanion.insert(
        accountId: bank,
        occurredAt: DateTime.utc(2026, 10, 1, 9),
        amountMinor: 1000000,
        direction: TransactionDirection.inflow,
        source: TransactionSource.manual,
      ),
    );
    await journal.rebuild();
    closed = await journal.balances(at: endOfOctober);
    expect(closed[(money, 'KES')], 750000);
    await LedgerControlsRepository(db).closePeriod(
      '2026-10',
      totals: {'money': closed[(money, 'KES')]!},
      at: now,
    );
  });

  test('Delete posts forward; Restore posts forward again', () async {
    await edits.delete(spend, reason: 'Typed twice');
    expect(await today(), 1000000);
    await octoberAsClosed();

    expect(await edits.restoreDeleted(spend), isTrue);
    expect(await today(), 750000);
    await octoberAsClosed();
  });

  test('Edit posts forward; Undo last edit posts forward again', () async {
    await edits.edit(
      spend,
      TransactionChanges(
        accountId: bank,
        occurredAt: DateTime.utc(2026, 10, 10, 9),
        amountMinor: 300000,
        currency: 'KES',
        direction: TransactionDirection.outflow,
      ),
    );
    expect(await today(), 700000);
    await octoberAsClosed();

    expect(await edits.undoEdit(spend), isTrue);
    expect(await today(), 750000);
    await octoberAsClosed();
  });
}
