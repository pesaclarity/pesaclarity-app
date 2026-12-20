// DB architecture review T1 (core tables): shared ledger invalidation.
//
// The journal's figures are read once per "ledger generation"
// (`JournalRepository.generation`, fed by `ledgerTableUpdates`), and every
// provider that reads money with one-off queries watches
// `ledgerChangesProvider`, fed by the same stream. A table the journal
// posts from that is missing from that stream leaves every screen on the
// previous generation until some unrelated write happens.
//
// Each test asserts the CORRECT behaviour; a failure proves a defect.
// Synthetic data only.
import 'package:drift/drift.dart' show TableUpdate, UpdateKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/books_adjustments_journal.dart';
import 'package:pesaclarity/src/data/repositories/consulting_journal.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/sharing/share_model.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/share_phones.dart';
import '../test/helpers/test_app.dart';

/// Whether an insert into [table], as drift reports a write made through
/// its API, reaches the shared ledger change stream. (An insert does not
/// propagate through foreign keys, so only the table itself counts.)
Future<bool> _reachesLedger(AppDatabase db, String table) async {
  var hits = 0;
  final sub = ledgerTableUpdates(db).listen((_) => hits++);
  await pumpEventQueue();
  hits = 0;
  db.notifyUpdates({TableUpdate(table, kind: UpdateKind.insert)});
  await pumpEventQueue();
  await sub.cancel();
  return hits > 0;
}

/// The tables the journal's own sync reads (`JournalRepository._records`,
/// `_withParts`, the triggers) plus the fingerprinted dependencies of the
/// consulting and adjustment entries it posts.
final _journalInputs = <String>{
  'transactions',
  'transaction_parts',
  'balance_records',
  'accounts',
  'categories',
  'payees',
  'declined_transfers',
  ...ConsultingJournal.dependencies,
  ...BooksAdjustmentsJournal.dependencies,
};

void main() {
  group('every table the journal posts from bumps the ledger generation', () {
    for (final table in _journalInputs.toList()..sort()) {
      test(table, () async {
        final db = openTestDatabase();
        expect(
          await _reachesLedger(db, table),
          isTrue,
          reason:
              '$table feeds journal postings but a write to it does not '
              'reach ledgerTableUpdates, so readJournal keeps the old '
              'generation and ledger providers do not recompute',
        );
      });
    }
  });

  test('saving an FX snapshot (a consulting journal input) moves the journal '
      'generation', () async {
    final db = openTestDatabase();
    // Opens (and seeds) the file first: seeding writes categories.
    await db.customSelect('SELECT 1').get();
    final journal = JournalRepository(db, changes: ledgerTableUpdates(db));
    addTearDown(journal.dispose);
    final before = journal.generation;
    await pumpEventQueue();
    await db
        .into(db.fxSnapshots)
        .insert(
          FxSnapshotsCompanion.insert(
            fromCurrency: 'USD',
            toCurrency: 'KES',
            rateMicros: 129500000,
            onDay: 20261120,
            source: 'manual',
            createdAt: eat(2026, 11, 20),
          ),
        );
    await pumpEventQueue();
    expect(journal.generation, greaterThan(before));
  });

  test('control: a transaction write moves the journal generation', () async {
    final db = openTestDatabase();
    await db.customSelect('SELECT 1').get();
    final journal = JournalRepository(db, changes: ledgerTableUpdates(db));
    addTearDown(journal.dispose);
    final before = journal.generation;
    await pumpEventQueue();
    final cash = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'EXAMPLE cash',
            type: AccountType.cash,
            openingDate: eat(2026, 1, 1),
          ),
        );
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: cash,
            occurredAt: eat(2026, 11, 20),
            amountMinor: kes(100),
            direction: TransactionDirection.outflow,
            source: TransactionSource.manual,
          ),
        );
    await pumpEventQueue();
    expect(journal.generation, greaterThan(before));
  });

  test('a transaction that arrives from another member of a shared space '
      'reaches the ledger change stream', () async {
    final me = Phone('EXAMPLE Owner');
    final jane = Phone('EXAMPLE Member');
    final cash = await me.account('EXAMPLE Cash box');
    await me.spend(cash, 'EXAMPLE Shop', 1000);
    await share(me, {jane: ShareRole.member});

    final janeCash = (await jane.db.select(jane.db.accounts).getSingle()).id;
    jane.now += const Duration(hours: 2).inMilliseconds;
    await jane.spend(janeCash, 'EXAMPLE Market', 2340);

    var hits = 0;
    final sub = ledgerTableUpdates(me.db).listen((_) => hits++);
    await pumpEventQueue();
    hits = 0;
    await jane.sendTo(me);
    await pumpEventQueue();
    await sub.cancel();

    // The row is there (share apply wrote it with raw SQL)...
    expect(await me.payees(), contains('EXAMPLE Market'));
    // ...but nothing told the ledger it changed.
    expect(
      hits,
      greaterThan(0),
      reason:
          'share apply writes transactions with customStatement, which '
          'drift does not report; Home, Activity and the journal generation '
          'stay on the old figures',
    );
  });
}
