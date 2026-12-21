// Audit B5: a closed month's totals changed after an edit, although the
// journal posts the edit forward into the open month. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/ledger_controls_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';

import '../helpers/test_app.dart';

int kes(int s) => s * 100;

Future<int> account(
  AppDatabase db,
  String name,
  AccountType type, {
  required DateTime opened,
  int opening = 0,
}) => db
    .into(db.accounts)
    .insert(
      AccountsCompanion.insert(
        name: name,
        type: type,
        openingDate: opened,
        openingBalanceMinor: Value(opening),
      ),
    );

Future<int> sms(
  AppDatabase db,
  int accountId,
  DateTime at,
  int amount, {
  int? balance,
  bool inflow = false,
  TransactionKind kind = TransactionKind.till,
  TransactionSource source = TransactionSource.sms,
}) => db
    .into(db.transactions)
    .insert(
      TransactionsCompanion.insert(
        accountId: accountId,
        occurredAt: at,
        amountMinor: amount,
        direction: inflow
            ? TransactionDirection.inflow
            : TransactionDirection.outflow,
        kind: Value(kind),
        source: source,
        balanceAfterMinor: Value(balance),
      ),
    );

void main() {
  group('B5 closed period', () {
    test(
      'a closed month\'s spending total does not change after an edit',
      () async {
        final db = openTestDatabase();
        final now = DateTime.utc(2026, 12, 14, 9);
        final journal = JournalRepository(db, clock: () => now);
        final bank = await account(
          db,
          'Sample bank',
          AccountType.bank,
          opened: DateTime.utc(2026, 9),
        );
        final spend = await sms(
          db,
          bank,
          DateTime.utc(2026, 10, 10, 9),
          kes(2500),
          source: TransactionSource.manual,
        );
        await sms(
          db,
          bank,
          DateTime.utc(2026, 10, 1, 9),
          kes(10000),
          inflow: true,
          kind: TransactionKind.received,
          source: TransactionSource.manual,
        );
        await journal.rebuild();
        final from = DateTime.utc(2026, 10);
        final to = DateTime.utc(2026, 11);
        Future<int> octoberSpending() async {
          final parts = await journal.read();
          final history = await DriftTransactionsRepository(db)
              .ledgerEntries(from: DateTime.utc(2026, 9), to: now);
          return LedgerTotals.of(
            history,
            from: from,
            to: to,
            journal: parts,
          ).spendingMinor;
        }

        final before = await octoberSpending();
        expect(before, kes(2500));
        await LedgerControlsRepository(db)
            .closePeriod('2026-10', totals: {'x': 0}, at: now);
        await (db.update(db.transactions)..where((t) => t.id.equals(spend)))
            .write(const TransactionsCompanion(amountMinor: Value(300000)));
        await journal.sync();
        // Journal balances at the end of October are kept ...
        expect(
          (await journal.balances(at: to))[(BookAccount.money(bank), 'KES')],
          kes(7500),
        );
        // ... but the October totals the app shows (Insights, Plan, Home)
        // now read 3,000.
        expect(await octoberSpending(), before);
      },
    );

    // The other side of the closed month: what the stored journal posted
    // where, read as the app reads it.
    Future<(JournalRepository, int, int)> october(
      AppDatabase db,
      DateTime now,
    ) async {
      final journal = JournalRepository(db, clock: () => now);
      final bank = await account(
        db,
        'Sample bank',
        AccountType.bank,
        opened: DateTime.utc(2026, 9),
      );
      final spend = await sms(
        db,
        bank,
        DateTime.utc(2026, 10, 10, 9),
        kes(2500),
        source: TransactionSource.manual,
      );
      await journal.rebuild();
      return (journal, bank, spend);
    }

    Future<int> spendingIn(
      AppDatabase db,
      JournalRepository journal,
      DateTime from,
      DateTime to,
      DateTime now,
    ) async => LedgerTotals.of(
      await DriftTransactionsRepository(db)
          .ledgerEntries(from: DateTime.utc(2026, 9), to: now),
      from: from,
      to: to,
      journal: await journal.read(),
    ).spendingMinor;

    test('the edit counts in the open month, as its correction', () async {
      final db = openTestDatabase();
      addTearDown(db.close);
      final now = DateTime.utc(2026, 12, 14, 9);
      final (journal, _, spend) = await october(db, now);
      await LedgerControlsRepository(db)
          .closePeriod('2026-10', totals: {'x': 0}, at: now);
      await (db.update(db.transactions)..where((t) => t.id.equals(spend)))
          .write(const TransactionsCompanion(amountMinor: Value(300000)));
      await journal.sync();
      final december = DateTime.utc(2026, 11, 30, 21);
      final decemberEnd = DateTime.utc(2026, 12, 31, 21);
      expect(
        await spendingIn(db, journal, december, decemberEnd, now),
        kes(500),
      );
      expect(
        await spendingIn(
          db,
          journal,
          DateTime.utc(2026, 10),
          DateTime.utc(2026, 11),
          now,
        ),
        kes(2500),
      );
    });

    test('an edit to an open month changes that month', () async {
      final db = openTestDatabase();
      addTearDown(db.close);
      final now = DateTime.utc(2026, 12, 14, 9);
      final (journal, _, spend) = await october(db, now);
      await (db.update(db.transactions)..where((t) => t.id.equals(spend)))
          .write(const TransactionsCompanion(amountMinor: Value(300000)));
      await journal.sync();
      expect(
        await spendingIn(
          db,
          journal,
          DateTime.utc(2026, 10),
          DateTime.utc(2026, 11),
          now,
        ),
        kes(3000),
      );
    });

    test('a payment added to a closed month counts in the open one', () async {
      final db = openTestDatabase();
      addTearDown(db.close);
      final now = DateTime.utc(2026, 12, 14, 9);
      final (journal, bank, _) = await october(db, now);
      await LedgerControlsRepository(db)
          .closePeriod('2026-10', totals: {'x': 0}, at: now);
      await sms(
        db,
        bank,
        DateTime.utc(2026, 10, 20, 9),
        kes(700),
        source: TransactionSource.manual,
      );
      await journal.sync();
      expect(
        await spendingIn(
          db,
          journal,
          DateTime.utc(2026, 10),
          DateTime.utc(2026, 11),
          now,
        ),
        kes(2500),
      );
      expect(
        await spendingIn(
          db,
          journal,
          DateTime.utc(2026, 11, 30, 21),
          DateTime.utc(2026, 12, 31, 21),
          now,
        ),
        kes(700),
      );
    });
  });
}
