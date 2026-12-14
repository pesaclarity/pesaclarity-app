// Post-forward (owner policy 2026-12-14): after October is closed, a
// change to an October transaction posts as a dated correction in the
// open period, with a reason naming October and the original. October's
// totals stay exactly as closed; today's balances follow the change; an
// unchanged entry is not reposted again. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/ledger_controls_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';

void main() {
  test('a closed month is never rewritten; the change posts forward', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final now = DateTime.utc(2026, 12, 14, 9);
    final journal = JournalRepository(db, clock: () => now);
    final bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 9),
          ),
        );
    final spend = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: bank,
            occurredAt: DateTime.utc(2026, 10, 10, 9),
            amountMinor: 250000,
            direction: TransactionDirection.outflow,
            source: TransactionSource.manual,
          ),
        );
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: bank,
            occurredAt: DateTime.utc(2026, 10, 1, 9),
            amountMinor: 1000000,
            direction: TransactionDirection.inflow,
            source: TransactionSource.manual,
          ),
        );
    await journal.rebuild();
    final endOfOctober = DateTime.utc(2026, 11, 1);
    final money = BookAccount.money(bank);
    final closedTotals = await journal.balances(at: endOfOctober);
    expect(closedTotals[(money, 'KES')], 750000);
    await LedgerControlsRepository(db).closePeriod(
      '2026-10',
      totals: {'money': closedTotals[(money, 'KES')]!},
      at: now,
    );

    // The October spending was really KES 3,000.00.
    await (db.update(db.transactions)..where((t) => t.id.equals(spend))).write(
      const TransactionsCompanion(amountMinor: Value(300000)),
    );
    await journal.rebuild();

    expect(await journal.balances(at: endOfOctober), closedTotals);
    expect((await journal.balances())[(money, 'KES')], 700000);
    expect(await journal.unbalanced(), isEmpty);
    final forwarded = await (db.select(
      db.journalEntries,
    )..where((j) => j.reason.isNotNull())).get();
    expect(forwarded, hasLength(2)); // the reversal and the new posting
    for (final f in forwarded) {
      expect(f.occurredAt.isAtSameMomentAs(now), isTrue);
      expect(f.reason, startsWith('Correction to 2026-10 (closed): '));
    }
    expect(
      forwarded.where((f) => f.reason!.contains('reverses entry ')),
      hasLength(1),
    );

    // Nothing changed since: no further entries.
    final count = (await db.select(db.journalEntries).get()).length;
    await journal.rebuild();
    expect((await db.select(db.journalEntries).get()).length, count);
  });
}
