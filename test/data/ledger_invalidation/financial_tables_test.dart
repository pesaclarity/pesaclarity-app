// Doc 20 Phase 0 step 1 (DB-11, DB-12, DB-13, DB-14): one list of the
// money tables feeds the ledger's change stream, the journal keeper and the
// journal's generation, and every write to a listed table reaches them.
//
// Synthetic data only: invented accounts, amounts and rates.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/database/financial_tables.dart';
import 'package:pesaclarity/src/data/repositories/account_edits.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/category_controls_repository.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/rate_history_repository.dart';
import 'package:pesaclarity/src/data/repositories/rate_store.dart';
import 'package:pesaclarity/src/data/repositories/sacco_links.dart';
import 'package:pesaclarity/src/data/repositories/stored_currency.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/debts/debt.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

/// Lets change notices and the keeper's sync run.
Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

/// How many notices [stream] gives while [write] runs.
Future<int> _notices(Stream<void> stream, Future<void> Function() write) async {
  var hits = 0;
  final sub = stream.listen((_) => hits++);
  await pumpEventQueue();
  hits = 0;
  await write();
  await pumpEventQueue();
  await sub.cancel();
  return hits;
}

void main() {
  group('the list', () {
    test('names every table of the schema once, each with a reason', () {
      final db = openTestDatabase();
      final groups = [
        FinancialTables.journalTables,
        FinancialTables.moneyTables,
        FinancialTables.notMoneyTables,
      ];
      for (final table in db.allTables) {
        final name = table.actualTableName;
        final inGroups = [
          for (final g in groups)
            if (g.containsKey(name)) g,
        ];
        expect(inGroups, hasLength(1), reason: '$name is in no group or two');
        expect(inGroups.single[name], isNotEmpty);
      }
      final known = {for (final t in db.allTables) t.actualTableName};
      for (final g in groups) {
        expect(known.containsAll(g.keys), isTrue, reason: '${g.keys}');
      }
    });

    test('no table left out holds an amount, but the journal itself', () {
      final db = openTestDatabase();
      for (final table in db.allTables) {
        final name = table.actualTableName;
        if (!FinancialTables.notMoneyTables.containsKey(name)) continue;
        if (name == 'postings') continue;
        expect(
          [
            for (final c in table.$columns)
              if (c.name.endsWith('_minor') || c.name.endsWith('_micros'))
                c.name,
          ],
          isEmpty,
          reason: '$name holds money but is left out',
        );
      }
    });

    test('the tables the brief found missing are followed', () {
      expect(
        FinancialTables.names,
        containsAll([
          'rate_snapshots',
          'transfer_evidence',
          'tombstones',
          'correction_trail',
          'sacco_details',
          'budget_revisions',
          'budget_snapshots',
          'budget_archives',
          'subscriptions',
          'account_rates',
          'daily_amounts',
          'preferred_fx_rates',
          'billing_rates',
          'retainer_schedules',
          'import_rows',
          'import_batches',
          'moved_transactions',
          'declined_transfers',
        ]),
      );
      // The settings make the journal post again (the base currency, own
      // rates), and each view follows the settings it reads itself.
      expect(FinancialTables.journalTables, contains('app_settings'));
      expect(FinancialTables.followedByTheirReaders, contains('app_settings'));
      expect(FinancialTables.names, isNot(contains('app_settings')));
    });
  });

  group('a write to each listed table', () {
    late AppDatabase db;
    setUp(() async {
      db = openTestDatabase();
      await db.customSelect('SELECT 1').get();
    });

    for (final name in FinancialTables.names.toList()..sort()) {
      test('$name refreshes the ledger, the generation and '
          'ledgerChangesProvider', () async {
        final container = ProviderContainer(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
        );
        addTearDown(container.dispose);
        final counts = <int>[];
        container.listen(
          ledgerChangesProvider,
          (_, next) => counts.add(next.value ?? 0),
          fireImmediately: true,
        );
        final journal = container.read(journalRepositoryProvider);
        final generation = journal.generation;
        await _settle();
        counts.clear();
        db.notifyUpdates({TableUpdate(name, kind: UpdateKind.update)});
        await _settle();
        expect(counts, isNotEmpty, reason: '$name: no ledger change');
        expect(journal.generation, greaterThan(generation));
      });
    }

    for (final name in FinancialTables.journalTables.keys.toList()..sort()) {
      test('$name makes the keeper post again', () async {
        expect(
          await _notices(
            FinancialTables.journalUpdates(db),
            () async =>
                db.notifyUpdates({TableUpdate(name, kind: UpdateKind.update)}),
          ),
          greaterThan(0),
        );
      });
    }

    test('the journal keeping its own note of the rates while a screen reads '
        'refreshes no view', () async {
      // Read once, with nothing listening, as a test or a job reads: a
      // refresh started by the read itself would leave it waiting.
      final container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);
      var changes = 0;
      container.listen(ledgerChangesProvider, (_, _) => changes++);
      await _settle();
      final journal = container.read(journalRepositoryProvider);
      await journal.sync();
      await _settle();
      expect(
        await DriftAppSettingsRepository(db).readJson('journal.exchangeRates'),
        isNotNull,
      );
      expect(changes, 0);
    });

    // Changed for decision D-20 (Phase 2): the books now post a one-off
    // ticked paid, so budget_items is a journal table; budget_moves is
    // still read only by screens.
    test('a table only views read does not make the keeper post', () async {
      expect(
        await _notices(
          FinancialTables.journalUpdates(db),
          () async => db.notifyUpdates({
            const TableUpdate('budget_moves', kind: UpdateKind.update),
          }),
        ),
        0,
      );
    });

    test(
      'an account marked for posting by hand makes the keeper post',
      () async {
        expect(
          await _notices(
            FinancialTables.journalUpdates(db),
            () => db
                .into(db.journalDirty)
                .insert(const JournalDirtyCompanion(accountId: Value(7))),
          ),
          greaterThan(0),
        );
      },
    );
  });

  group('rates', () {
    late AppDatabase db;
    late DriftTransactionsRepository transactions;
    late int shillings;
    late int dollars;
    final monthEnd = eat(2026, 12, 1, 0);

    Future<int> account(String name, String currency, int balance) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: AccountType.bank,
            currency: Value(currency),
            openingBalanceMinor: Value(balance),
            openingDate: eat(2026, 11, 1, 0),
          ),
        );

    ExchangeRates rate(double usdInShillings) => ExchangeRates(
      base: 'KES',
      rates: {'KES': 1, 'USD': 1 / usdInShillings},
      fetchedAt: eat(2026, 11, 21, 7),
    );

    /// KES 13,050 out of the shilling account at 10:00 on 21 November and
    /// USD 100 into the dollar account at 10:02, matched by the person.
    Future<void> exchange() async {
      var n = 0;
      TransactionsCompanion tx(
        int accountId,
        int minute,
        int amount,
        String currency,
        TransactionDirection direction,
      ) => TransactionsCompanion.insert(
        accountId: accountId,
        occurredAt: eat(2026, 11, 21, 10, minute),
        amountMinor: amount,
        currency: Value(currency),
        direction: direction,
        kind: const Value(TransactionKind.bank),
        source: TransactionSource.sms,
        dedupeKey: Value('rate-${n++}'),
      );
      await transactions.addNew([
        tx(shillings, 0, kes(13050), 'KES', TransactionDirection.outflow),
      ]);
      await transactions.addNew([
        tx(dollars, 2, 10000, 'USD', TransactionDirection.inflow),
      ]);
      final rows = await (db.select(
        db.transactions,
      )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
      await transactions.match(rows[0].id, rows[1].id);
    }

    Future<int> cost(JournalRepository journal) async {
      await journal.sync();
      return (await journal.balances())[(BookAccount.exchangeCost, 'KES')] ?? 0;
    }

    /// The exchange cost as stored, read straight from the postings.
    Future<int> stored() async {
      final rows = await db
          .customSelect(
            'SELECT COALESCE(SUM(p.amount_minor), 0) AS s FROM postings p '
            "WHERE p.account = ? AND p.currency = 'KES'",
            variables: [Variable(BookAccount.exchangeCost.key)],
          )
          .getSingle();
      return rows.read<int>('s');
    }

    /// 21 November's rates written again: what `rate_snapshots` kept and
    /// what the rate store keeps, as a restore would leave both.
    Future<void> rewriteDay(ExchangeRates rates) async {
      await (db.update(db.rateSnapshots)
            ..where((r) => r.day.equals('2026-11-21')))
          .write(RateSnapshotsCompanion(rates: Value(_json(rates))));
      await (db.delete(
        db.datedRates,
      )..where((r) => r.kind.equals('day') & r.day.equals('2026-11-21'))).go();
      await RateStore.copyDay(db, CalendarDate(2026, 11, 21), rates);
    }

    setUp(() async {
      db = openTestDatabase();
      transactions = DriftTransactionsRepository(db);
      shillings = await account('EXAMPLE Bank KES', 'KES', kes(50000));
      dollars = await account('EXAMPLE Bank USD', 'USD', 0);
    });

    test('a rate rewritten for a day that already had one posts the '
        'exchange again: KES 13,050 for USD 100 costs 130 at 129.20 and 100 '
        'at 129.50', () async {
      final journal = JournalRepository(db, clock: () => monthEnd);
      await DriftRateHistoryRepository(db)
          .keep(CalendarDate(2026, 11, 21), rate(129.2));
      await exchange();
      expect(await cost(journal), kes(130));
      // The day's rates written again, as a restore or another member's
      // phone can: same day, same number of days kept. In the exact rate
      // store, which every reader reads since version 102 (D4).
      await rewriteDay(rate(129.5));
      expect(await cost(journal), kes(100));
      // Nothing stored was edited: the old cost was reversed.
      expect((await journal.rebuild()).changed, isFalse);
    });

    test('the keeper posts a rewritten rate by itself', () async {
      final keeper = JournalKeeper(
        db,
        journal: JournalRepository(db, clock: () => monthEnd),
      )..start();
      addTearDown(keeper.stop);
      await DriftRateHistoryRepository(db)
          .keep(CalendarDate(2026, 11, 21), rate(129.2));
      await exchange();
      await _settle();
      await keeper.idle;
      expect(await stored(), kes(130));
      await rewriteDay(rate(129.5));
      await _settle();
      await keeper.idle;
      // Read straight from the postings: no read synced it.
      expect(await stored(), kes(100));
    });

    test(
      'the keeper posts again when the person sets their own rate: '
      'KES 13,050 for USD 100 costs 130 at 129.20 and 100 at 129.50',
      () async {
        final keeper = JournalKeeper(
          db,
          journal: JournalRepository(db, clock: () => monthEnd),
        )..start();
        addTearDown(keeper.stop);
        final settings = DriftAppSettingsRepository(db);
        // As the currency settings save it since version 102 (D4): the
        // setting, and the rate store every reader reads.
        Future<void> ownRate(double usdInShillings) async {
          await settings.writeJson(currencySettingsKey, {
            'base': 'KES',
            'ownRates': {'USD': 1 / usdInShillings},
          });
          await RateStore.setOwn(db, 'KES', {'USD': 1 / usdInShillings});
        }

        await ownRate(129.2);
        await exchange();
        await _settle();
        await keeper.idle;
        expect(await stored(), kes(130));
        await ownRate(129.5);
        await _settle();
        await keeper.idle;
        expect(await stored(), kes(100));
      },
    );
  });

  group('raw SQL tells the ledger (DB-14)', () {
    late AppDatabase db;
    setUp(() async {
      db = openTestDatabase();
      await db.customSelect('SELECT 1').get();
    });

    test('merging SACCOs', () async {
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'EXAMPLE Sacco',
              type: AccountType.sacco,
              openingDate: eat(2026, 1, 1),
            ),
          );
      await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              lender: 'EXAMPLE Sacco loan',
              type: DebtType.saccoLoan,
              startingBalanceMinor: kes(10000),
            ),
          );
      final hits = await _notices(
        FinancialTables.updates(db),
        () => mergeSaccos(db, eat(2026, 11, 1)),
      );
      expect(hits, greaterThan(0));
      final details = await db.select(db.saccoDetails).get();
      expect(details.single.loanDebtId, isNotNull);
    });

    test('merging categories', () async {
      final repo = CategoryControlsRepository(db);
      Future<int> category(String name) => db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(name: name, type: CategoryType.expense),
          );
      final from = await category('EXAMPLE Snacks');
      final into = await category('EXAMPLE Food');
      await db
          .into(db.budgetItems)
          .insert(
            BudgetItemsCompanion.insert(
              month: 202611,
              name: 'EXAMPLE Snacks',
              categoryId: Value(from),
              amountMinor: kes(500),
              kind: BudgetItemKind.oneOff,
            ),
          );
      final seen = <String>{};
      final sub = db.tableUpdates().listen(
        (u) => seen.addAll(u.map((t) => t.table)),
      );
      final id = await repo.merge(from, into, at: eat(2026, 11, 2));
      await pumpEventQueue();
      expect(seen, contains('budget_items'));
      seen.clear();
      await repo.undoMerge(id, at: eat(2026, 11, 3));
      await pumpEventQueue();
      await sub.cancel();
      expect(seen, contains('budget_items'));
    });

    test('folding an account into another', () async {
      Future<int> account(String name) => db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: name,
              type: AccountType.bank,
              openingDate: eat(2026, 1, 1),
            ),
          );
      final from = await account('EXAMPLE Old');
      final to = await account('EXAMPLE New');
      await db
          .into(db.movedTransactions)
          .insert(
            MovedTransactionsCompanion.insert(
              accountId: from,
              dedupeKey: 'k1',
              spaceId: 'EXAMPLE-space',
            ),
          );
      final seen = <String>{};
      final sub = db.tableUpdates().listen(
        (u) => seen.addAll(u.map((t) => t.table)),
      );
      await AccountEdits(db).moveAndRemove(from, to);
      await pumpEventQueue();
      await sub.cancel();
      expect(seen, contains('moved_transactions'));
    });
  });

  test('a debt edit needs no posting again: the journal posts payments by '
      'whether they name a debt, never by its details', () async {
    final db = openTestDatabase();
    final journal = JournalRepository(db, clock: () => eat(2026, 12, 1, 0));
    final cash = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'EXAMPLE Cash',
            type: AccountType.cash,
            openingBalanceMinor: Value(kes(5000)),
            openingDate: eat(2026, 11, 1, 0),
          ),
        );
    final repo = DriftDebtsRepository(db);
    final debt = await repo.addFamilyLoan(
      lender: 'EXAMPLE Aunt',
      startingBalanceMinor: kes(3000),
    );
    Future<Map<(BookAccount, String), int>> balances() async {
      await journal.sync();
      return journal.balances();
    }

    Future<void> move(int day, int amount, TransactionDirection way) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: cash,
            occurredAt: eat(2026, 11, day),
            amountMinor: amount,
            direction: way,
            kind: const Value(TransactionKind.sent),
            source: TransactionSource.manual,
            debtId: Value(debt),
          ),
        );
    // KES 3,000 borrowed into KES 5,000 cash, then KES 1,000 paid back:
    // KES 7,000 in cash.
    await move(2, kes(3000), TransactionDirection.inflow);
    await move(10, kes(1000), TransactionDirection.outflow);
    final paid = await balances();
    expect(paid[(BookAccount.money(cash), 'KES')], kes(7000));
    await repo.updateDetails(
      debt,
      const DebtDetails(
        lender: 'EXAMPLE Aunt Wanjiru',
        type: DebtType.bankLoan,
        annualRateBasisPoints: 1200,
        minimumPaymentMinor: 50000,
        isFormal: true,
      ),
    );
    // Whatever the debt is now called or how formal it is, every balance
    // stays as it was.
    expect(await balances(), paid);
    // And what is stored is what the records post today.
    expect((await journal.rebuild()).changed, isFalse);
  });
}

String _json(ExchangeRates rates) =>
    '{"base":"${rates.base}","rates":{"KES":1,"USD":${rates.rates['USD']}},'
    '"fetchedAt":"${rates.fetchedAt.toIso8601String()}"}';
