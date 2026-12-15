// Version 85 (doc 15 §A.6 `_guardNullMemoEntries`, approved by the owner
// 2026-12-15): the journal's duplicate guard also checks entries without a
// memo, keyed on source kind, source id, account, memo (empty when
// missing) and posting currency; exchange entries also compare the posting
// account, so a transaction's account-side and transfer exchange entries
// both post. A file that already breaks the key keeps every row and the
// v82 guard; the ids are reported. Synthetic data.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_guard.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';

/// Takes a current file back to version 84: the v82 guard.
const v85Downgrades = [
  'DROP TRIGGER IF EXISTS $journalGuardTrigger',
  ...journalGuardV82Statements,
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v85'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// Adds a balanced entry and returns its id.
  Future<int> entry(
    AppDatabase db, {
    String kind = 'transaction',
    int source = 5,
    int? account = 1,
    String? memo,
    int? reverses,
    String currency = 'KES',
    List<(String, int)>? lines,
  }) async {
    await db.customStatement(
      'INSERT INTO journal_entries (occurred_at, source_kind, source_id, '
      'memo, reverses, recorded_at, account_id) VALUES (1767225600, ?, ?, '
      '?, ?, 1767225600, ?)',
      [kind, source, memo, reverses, account],
    );
    final id =
        (await db
                .customSelect('SELECT MAX(id) AS id FROM journal_entries')
                .getSingle())
            .read<int>('id');
    final sign = reverses == null ? 1 : -1;
    for (final (acc, minor)
        in lines ??
            [('money:$account', 50000), ('uncategorisedIncome', -50000)]) {
      await db.customStatement(
        'INSERT INTO postings (entry_id, account, amount_minor, currency) '
        'VALUES (?, ?, ?, ?)',
        [id, acc, minor * sign, currency],
      );
    }
    return id;
  }

  Future<File> v84(Future<void> Function(AppDatabase db) seed) async {
    final file = File('${dir.path}/old.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    await db.customStatement('PRAGMA foreign_keys = OFF');
    for (final s in v85Downgrades) {
      await db.customStatement(s);
    }
    await seed(db);
    await db.customStatement('PRAGMA user_version = 84');
    await db.close();
    return file;
  }

  Future<Map<String, Object?>?> report(AppDatabase db) async {
    final row = await db
        .customSelect(
          'SELECT value FROM app_settings WHERE key = ?',
          variables: const [Variable(AppDatabase.ledgerIndexReportKey)],
        )
        .getSingle();
    return ((jsonDecode(row.read<String>('value')) as Map)['v85'] as Map?)
        ?.cast<String, Object?>();
  }

  Future<String?> trigger(AppDatabase db) async =>
      (await db
              .customSelect(
                "SELECT sql FROM sqlite_master WHERE type = 'trigger' AND name = ?",
                variables: const [Variable(journalGuardTrigger)],
              )
              .getSingleOrNull())
          ?.read<String>('sql');

  Future<List<Map<String, Object?>>> rows(AppDatabase db, String t) async => [
    for (final r in await db.customSelect('SELECT * FROM $t ORDER BY id').get())
      r.data,
  ];

  test('from 84 without conflicts: the null-memo guard is made', () async {
    final file = await v84((db) async {
      await entry(db);
      await entry(db, source: 6);
    });
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await trigger(db), contains('COALESCE'));
    expect((await report(db))!['indexCreated'], isTrue);
    expect((await report(db))!['conflictingEntryIds'], isEmpty);
    expect(await rows(db, 'journal_entries'), hasLength(2));
  });

  test(
    'from 84 with null-memo duplicates: nothing changes, ids kept',
    () async {
      late int a, b;
      late List<Map<String, Object?>> entries, postings;
      final file = await v84((db) async {
        a = await entry(db);
        b = await entry(db);
        // A reversed pair is not a conflict.
        final c = await entry(db, source: 6);
        await entry(db, source: 6, reverses: c);
        await entry(db, source: 6);
        entries = await rows(db, 'journal_entries');
        postings = await rows(db, 'postings');
      });
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await rows(db, 'journal_entries'), entries);
      expect(await rows(db, 'postings'), postings);
      final sql = await trigger(db);
      expect(
        sql,
        contains('n.memo IS NOT NULL'),
        reason: 'the v82 guard stays',
      );
      expect((await report(db))!['indexCreated'], isFalse);
      expect((await report(db))!['conflictingEntryIds'], [a, b]);
    },
  );

  group('with the v85 guard', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('legitimate multi-entry postings still pass', () async {
      // Transaction 5 moved in USD on a KES account and is one side of a
      // cross-currency own transfer: its own entry, its account-side
      // exchange entry and its transfer exchange entry, same currency.
      await entry(db, currency: 'USD');
      await entry(
        db,
        kind: 'exchange',
        lines: [('money:1', 50000), ('currencyExchange', -50000)],
      );
      await entry(
        db,
        kind: 'exchange',
        lines: [('ownTransfers', 50000), ('currencyExchange', -50000)],
      );
      // The same source on another account, and consulting by memo.
      await entry(db, account: 2);
      await entry(
        db,
        kind: 'consulting',
        source: 7,
        account: null,
        memo: 'consulting/7/issue:1/USD',
        currency: 'USD',
      );
      await entry(
        db,
        kind: 'consulting',
        source: 7,
        account: null,
        memo: 'consulting/7/pay:2/USD',
        currency: 'USD',
      );
      // The same memo in another currency.
      await entry(
        db,
        kind: 'consulting',
        source: 7,
        account: null,
        memo: 'consulting/7/pay:2/USD',
        currency: 'EUR',
      );
      expect(await rows(db, 'journal_entries'), hasLength(7));
      expect(await JournalRepository(db).unbalanced(), isEmpty);
    });

    test('an exact null-memo duplicate is refused atomically', () async {
      await entry(db);
      await expectLater(
        db.transaction(() => entry(db)),
        throwsA(isA<SqliteException>()),
      );
      final ex = [('money:1', 50000), ('currencyExchange', -50000)];
      await entry(db, kind: 'exchange', lines: ex);
      await expectLater(
        db.transaction(() => entry(db, kind: 'exchange', lines: ex)),
        throwsA(isA<SqliteException>()),
      );
      expect(await rows(db, 'journal_entries'), hasLength(2));
      expect(await rows(db, 'postings'), hasLength(4));
    });

    test('a reversal frees the key for the repost', () async {
      final a = await entry(db);
      await entry(db, reverses: a);
      await entry(
        db,
        lines: [('money:1', 60000), ('uncategorisedIncome', -60000)],
      );
      expect(await rows(db, 'journal_entries'), hasLength(3));
    });

    test('rebuilding a real journal twice adds nothing', () async {
      final bank = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Sample bank',
              type: AccountType.bank,
              openingDate: DateTime.utc(2026),
            ),
          );
      for (final (day, minor) in [(2, 500000), (3, 120000)]) {
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                accountId: bank,
                occurredAt: DateTime.utc(2026, 3, day),
                amountMinor: minor,
                direction: TransactionDirection.inflow,
                source: TransactionSource.manual,
              ),
            );
      }
      final journal = JournalRepository(db);
      await journal.rebuild();
      final first = await rows(db, 'journal_entries');
      await journal.rebuild();
      expect(await rows(db, 'journal_entries'), first);
      await db.customStatement(
        'UPDATE transactions SET amount_minor = 510000 WHERE amount_minor = 500000',
      );
      await journal.sync();
      expect(await journal.unbalanced(), isEmpty);
    });
  });
}
