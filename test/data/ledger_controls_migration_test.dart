// Version 81 (doc 15 §A.6, approved by the owner 2026-12-14 as one step):
// ledger controls, plan payments, tax obligations, income class, client
// merge dismissals and retainer schedules. One transaction, idempotent,
// nothing dropped, no row rewritten, journal unchanged. Synthetic data.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/upgrade_guard.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';

import 'links_and_foundations_schema_test.dart' show v101Downgrades;

/// Takes a current file back to version 80.
final v81Downgrades = [
  'DROP INDEX IF EXISTS reconciliation_exceptions_window',
  'DROP INDEX IF EXISTS tax_obligations_period',
  for (final t in [
    'debt_interest_adjustments',
    'reconciliation_exceptions',
    'period_closes',
    'plan_payments',
    'tax_payment_allocations',
    'tax_obligations',
    'client_merge_dismissals',
    'retainer_schedules',
  ])
    'DROP TABLE IF EXISTS $t',
  'ALTER TABLE journal_entries DROP COLUMN reason',
  'ALTER TABLE categories DROP COLUMN income_class',
];

const _newTables = [
  'debt_interest_adjustments',
  'reconciliation_exceptions',
  'period_closes',
  'plan_payments',
  'tax_obligations',
  'tax_payment_allocations',
  'client_merge_dismissals',
  'retainer_schedules',
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v81'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// A version-80 file with two accounts, transactions and their journal.
  Future<File> v80({List<String> extra = const []}) async {
    final file = File('${dir.path}/old.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    final bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026),
          ),
        );
    for (final (amount, d) in [
      (500000, TransactionDirection.inflow),
      (120000, TransactionDirection.outflow),
    ]) {
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: bank,
              occurredAt: DateTime.utc(2026, 3, 2),
              amountMinor: amount,
              direction: d,
              source: TransactionSource.manual,
            ),
          );
    }
    await JournalRepository(db).rebuild();
    await db.customStatement('PRAGMA foreign_keys = OFF');
    for (final s in [...v101Downgrades, ...v81Downgrades, ...extra]) {
      await db.customStatement(s);
    }
    await db.customStatement('PRAGMA user_version = 80');
    await db.close();
    return file;
  }

  Future<Map<String, Object?>> snapshot(AppDatabase db) async {
    Future<List<Map<String, Object?>>> all(String t) async => [
      for (final r
          in await db.customSelect('SELECT * FROM $t ORDER BY 1').get())
        {
          for (final MapEntry(:key, :value) in r.data.entries)
            if (key != 'reason' && key != 'income_class') key: value,
        },
    ];
    return {
      for (final t in [
        'accounts',
        'transactions',
        'journal_entries',
        'postings',
        'categories',
        'debts',
        'recurring',
      ])
        t: await all(t),
    };
  }

  Future<int> version(AppDatabase db) async =>
      (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
        'user_version',
      );

  Future<Set<String>> tables(AppDatabase db) async => {
    for (final r
        in await db
            .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
            .get())
      r.read<String>('name'),
  };

  test('from 80: new tables empty, every row and the journal kept', () async {
    final file = await v80();
    final before = AppDatabase(NativeDatabase(file));
    // Read without upgrading: the old executor at version 80.
    await before.close();
    final raw = NativeDatabase(file);
    await raw.ensureOpen(_NoUpgrade());
    final oldJournal = await raw.runSelect(
      'SELECT * FROM journal_entries ORDER BY id',
      [],
    );
    final oldPostings = await raw.runSelect(
      'SELECT * FROM postings ORDER BY id',
      [],
    );
    final oldTx = await raw.runSelect('SELECT * FROM transactions', []);
    await raw.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await version(db), AppDatabase.latestSchemaVersion);
    expect(await tables(db), containsAll(_newTables));
    for (final t in _newTables) {
      final n = await db
          .customSelect('SELECT COUNT(*) AS n FROM $t')
          .getSingle();
      expect(n.read<int>('n'), 0, reason: t);
    }
    final journal = await db
        .customSelect('SELECT * FROM journal_entries ORDER BY id')
        .get();
    expect(journal, hasLength(oldJournal.length));
    for (var i = 0; i < journal.length; i++) {
      for (final MapEntry(:key, :value) in oldJournal[i].entries) {
        expect(journal[i].data[key], value, reason: key);
      }
      expect(journal[i].data['reason'], isNull);
    }
    expect([
      for (final r
          in await db.customSelect('SELECT * FROM postings ORDER BY id').get())
        r.data,
    ], oldPostings);
    expect([
      for (final r in await db.customSelect('SELECT * FROM transactions').get())
        r.data,
    ], oldTx);
    expect(await JournalRepository(db).unbalanced(), isEmpty);
    // No category gets an income class it was not given.
    final classed = await db
        .customSelect(
          'SELECT COUNT(*) AS n FROM categories WHERE income_class IS NOT NULL',
        )
        .getSingle();
    expect(classed.read<int>('n'), 0);
    // Actual balances, not only a balanced journal.
    final balances = await JournalRepository(db).read();
    expect(balances, isNotNull);
    final money = await db
        .customSelect(
          "SELECT SUM(CASE direction WHEN 'inflow' THEN amount_minor "
          'ELSE -amount_minor END) AS b FROM transactions',
        )
        .getSingle();
    expect(money.read<int>('b'), 380000);
  });

  test('the duplicate-live check is reported and nothing is deleted', () async {
    final file = await v80();
    // Two live entries for one source, as a consulting invoice in two
    // currencies has by design.
    var db = AppDatabase(NativeDatabase(file));
    await db.close();
    final raw = NativeDatabase(file);
    await raw.ensureOpen(_NoUpgrade());
    final first = (await raw.runSelect(
      'SELECT * FROM journal_entries ORDER BY id LIMIT 1',
      [],
    )).single;
    await raw.runInsert(
      'INSERT INTO journal_entries (occurred_at, source_kind, source_id, '
      'recorded_at, account_id) VALUES (?, ?, ?, ?, ?)',
      [
        first['occurred_at'],
        first['source_kind'],
        first['source_id'],
        first['recorded_at'],
        first['account_id'],
      ],
    );
    final count = (await raw.runSelect(
      'SELECT COUNT(*) AS n FROM journal_entries',
      [],
    )).single['n'];
    await raw.close();

    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await version(db), AppDatabase.latestSchemaVersion);
    final after = await db
        .customSelect('SELECT COUNT(*) AS n FROM journal_entries')
        .getSingle();
    expect(after.read<int>('n'), count);
    final report = await db
        .customSelect(
          'SELECT value FROM app_settings WHERE key = ?',
          variables: const [Variable(AppDatabase.ledgerIndexReportKey)],
        )
        .getSingle();
    final json = jsonDecode(report.read<String>('value')) as Map;
    // Version 82's guard keys on the memo and currency too: an entry with
    // no memo is not one of its conflicts, so the guard is made.
    expect(json['indexCreated'], isTrue);
    expect(json['conflictingEntryIds'], isEmpty);
    expect(json['duplicateLive'], [
      {
        'source': first['source_kind'],
        'sourceId': first['source_id'],
        'entries': 2,
      },
    ]);
  });

  test('the step runs twice without harm', () async {
    final file = await v80();
    var db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    final first = await snapshot(db);
    await db.customStatement('PRAGMA user_version = 80');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await version(db), AppDatabase.latestSchemaVersion);
    expect(await snapshot(db), first);
    final cols = [
      for (final r
          in await db.customSelect('PRAGMA table_info(journal_entries)').get())
        r.read<String>('name'),
    ];
    expect(cols.where((c) => c == 'reason'), hasLength(1));
  });

  test('a failure mid-step leaves version 80 and nothing half made', () async {
    // A view named like a later part of the step blocks it after the first
    // tables are made.
    final file = await v80(
      extra: ['CREATE VIEW tax_obligations_period AS SELECT 1'],
    );
    UpgradeFailure? failed;
    final db = AppDatabase(
      NativeDatabase(file),
      upgradeGuard: UpgradeGuard(onFailure: (f) => failed = f),
    );
    await expectLater(db.customSelect('SELECT 1').get(), throwsA(anything));
    await db.close();
    expect(failed?.step, 81);
    final raw = NativeDatabase(file);
    await raw.ensureOpen(_NoUpgrade());
    final v = (await raw.runSelect('PRAGMA user_version', [])).single;
    expect(v.values.single, 80);
    final names = {
      for (final r in await raw.runSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table'",
        [],
      ))
        r['name'],
    };
    for (final t in _newTables) {
      expect(names, isNot(contains(t)), reason: t);
    }
    final cols = {
      for (final r in await raw.runSelect(
        'PRAGMA table_info(journal_entries)',
        [],
      ))
        r['name'],
    };
    expect(cols, isNot(contains('reason')));
    await raw.close();
  });

  test('new rows are checked', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await expectLater(
      db.customStatement(
        "UPDATE categories SET income_class = 'salary' WHERE id = 1",
      ),
      throwsA(isA<SqliteException>()),
    );
    await expectLater(
      db.customStatement(
        'INSERT INTO plan_payments (recurring_id, due_on, amount_minor, '
        "paid_on, status, created_at) VALUES (1, 0, 100, 0, 'done', 0)",
      ),
      throwsA(isA<SqliteException>()),
    );
    await expectLater(
      db.customStatement(
        'INSERT INTO debt_interest_adjustments (debt_id, on_date, '
        'amount_minor, reason, lender_balance_minor, app_balance_minor, '
        "created_at) VALUES (1, 0, 100, '  ', 0, 0, 0)",
      ),
      throwsA(isA<SqliteException>()),
    );
  });
}

class _NoUpgrade extends QueryExecutorUser {
  @override
  int get schemaVersion => 80;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}
