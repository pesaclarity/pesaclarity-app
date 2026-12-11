import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';

import '../../helpers/test_app.dart';
import '../fixtures.dart';

JournalEntry entryOf(List<JournalLine> lines) => JournalEntry(
  source: JournalSource.transaction,
  sourceId: 7,
  at: eat(2026, 10, 1),
  currency: 'KES',
  lines: lines,
);

void main() {
  group('posting refuses an unbalanced entry', () {
    test('debits 1,023 against credits 1,000 is refused', () {
      final e = entryOf(const [
        JournalLine(BookAccount.awaitingPayee, 102300),
        JournalLine(BookAccount.currencyExchange, -100000),
      ]);
      expect(e.isBalanced, isFalse);
      expect(
        e.checkBalanced,
        throwsA(
          isA<UnbalancedJournalEntry>()
              .having((x) => x.debitsMinor, 'debits', 102300)
              .having((x) => x.creditsMinor, 'credits', 100000)
              .having(
                (x) => '$x',
                'message',
                contains('debits 102300 != credits 100000 KES'),
              ),
        ),
      );
    });

    test('a balanced entry passes', () {
      final e = entryOf(const [
        JournalLine(BookAccount.awaitingPayee, 102300),
        JournalLine(BookAccount.currencyExchange, -102300),
      ]);
      expect(e.checkBalanced, returnsNormally);
    });
  });

  test('an unbalanced entry already stored does not stop a sync', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    final id = await db
        .into(db.journalEntries)
        .insert(
          JournalEntriesCompanion.insert(
            occurredAt: eat(2026, 10, 1),
            sourceKind: JournalSource.transaction,
            sourceId: 99,
            recordedAt: eat(2026, 10, 1),
          ),
        );
    await db
        .into(db.postings)
        .insert(
          PostingsCompanion.insert(
            entryId: id,
            account: BookAccount.awaitingPayee.key,
            amountMinor: 50000,
            currency: 'KES',
          ),
        );
    final journal = JournalRepository(db);
    expect(await journal.unbalanced(), [id]);
    await expectLater(journal.sync(), completes);
    // Still stored, never edited: the journal is append-only.
    expect(await journal.unbalanced(), contains(id));
  });
}
