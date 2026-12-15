// Version 82 (doc 15 §A.6, approved by the owner 2026-12-15): the
// journal's duplicate-posting guard on (source, source id, currency, memo)
// for live entries. A file that already breaks the key keeps every row and
// gets no guard; its conflicting entry ids are reported. Synthetic data.
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_guard.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';

/// Takes a current file back to version 81.
const v82Downgrades = [
  'DROP TRIGGER IF EXISTS $journalGuardTrigger',
  'DROP INDEX IF EXISTS journal_entries_source',
  'DROP INDEX IF EXISTS journal_entries_reverses',
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v82'));
  tearDown(() => dir.deleteSync(recursive: true));

  /// Adds a balanced consulting entry for invoice 7 and returns its id.
  Future<int> entry(
    AppDatabase db, {
    required String memo,
    required String currency,
    int? reverses,
    int amount = 150000,
  }) async {
    await db.customStatement(
      'INSERT INTO journal_entries (occurred_at, source_kind, source_id, '
      "memo, reverses, recorded_at) VALUES (1767225600, 'consulting', 7, "
      '?, ?, 1767225600)',
      [memo, reverses],
    );
    final id =
        (await db
                .customSelect('SELECT MAX(id) AS id FROM journal_entries')
                .getSingle())
            .read<int>('id');
    final sign = reverses == null ? 1 : -1;
    for (final (account, minor) in [
      ('receivable', amount * sign),
      ('consultingRevenue', -amount * sign),
    ]) {
      await db.customStatement(
        'INSERT INTO postings (entry_id, account, amount_minor, currency) '
        'VALUES (?, ?, ?, ?)',
        [id, account, minor, currency],
      );
    }
    return id;
  }

  /// A version-81 file holding [seed]'s entries.
  Future<File> v81(Future<void> Function(AppDatabase db) seed) async {
    final file = File('${dir.path}/old.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    await db.customStatement('PRAGMA foreign_keys = OFF');
    for (final s in v82Downgrades) {
      await db.customStatement(s);
    }
    await seed(db);
    await db.customStatement('PRAGMA user_version = 81');
    await db.close();
    return file;
  }

  Future<Map<String, Object?>> report(AppDatabase db) async {
    final row = await db
        .customSelect(
          'SELECT value FROM app_settings WHERE key = ?',
          variables: const [Variable(AppDatabase.ledgerIndexReportKey)],
        )
        .getSingle();
    return (jsonDecode(row.read<String>('value')) as Map)
        .cast<String, Object?>();
  }

  Future<bool> guarded(AppDatabase db) async =>
      (await db
              .customSelect(
                "SELECT 1 FROM sqlite_master WHERE type = 'trigger' AND name = ?",
                variables: const [Variable(journalGuardTrigger)],
              )
              .get())
          .isNotEmpty;

  Future<List<Map<String, Object?>>> rows(AppDatabase db, String t) async => [
    for (final r in await db.customSelect('SELECT * FROM $t ORDER BY id').get())
      r.data,
  ];

  test('a new file has the guard', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    expect(await guarded(db), isTrue);
  });

  test('from 81 without conflicts: guard made, rows kept', () async {
    final file = await v81((db) async {
      // One invoice event in two currencies, and a second event.
      await entry(db, memo: 'consulting/7/issue:1/USD', currency: 'USD');
      await entry(db, memo: 'consulting/7/issue:1/KES', currency: 'KES');
      await entry(db, memo: 'consulting/7/pay:2/USD', currency: 'USD');
    });

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.read<int>('user_version'), AppDatabase.latestSchemaVersion);
    expect(await guarded(db), isTrue);
    final r = await report(db);
    expect(r['indexCreated'], isTrue);
    expect(r['conflictingEntryIds'], isEmpty);
    expect(await rows(db, 'journal_entries'), hasLength(3));
    expect(await rows(db, 'postings'), hasLength(6));
  });

  test('from 81 with duplicates: no row changed and no guard', () async {
    late int a, b;
    late List<Map<String, Object?>> entries, postings;
    final file = await v81((db) async {
      a = await entry(db, memo: 'consulting/7/issue:1/USD', currency: 'USD');
      b = await entry(db, memo: 'consulting/7/issue:1/USD', currency: 'USD');
      // A reversed pair under the same key is not a conflict.
      final c = await entry(
        db,
        memo: 'consulting/7/pay:2/USD',
        currency: 'USD',
      );
      await entry(
        db,
        memo: 'consulting/7/pay:2/USD',
        currency: 'USD',
        reverses: c,
      );
      await entry(db, memo: 'consulting/7/pay:2/USD', currency: 'USD');
      entries = await rows(db, 'journal_entries');
      postings = await rows(db, 'postings');
    });

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await rows(db, 'journal_entries'), entries);
    expect(await rows(db, 'postings'), postings);
    expect(entries, hasLength(5));
    expect(postings, hasLength(10));
    expect(await guarded(db), isFalse);
    final r = await report(db);
    expect(r['indexCreated'], isFalse);
    expect(r['conflictingEntryIds'], [a, b]);
    // The step only reads the journal: run it again from 81, same rows.
    await db.customStatement('PRAGMA user_version = 81');
    await db.close();
    final again = AppDatabase(NativeDatabase(file));
    addTearDown(again.close);
    expect(await rows(again, 'journal_entries'), entries);
    expect(await rows(again, 'postings'), postings);
    expect(await guarded(again), isFalse);
  });

  group('with the guard', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('several entries per source and id still post', () async {
      await entry(db, memo: 'consulting/7/issue:1/USD', currency: 'USD');
      await entry(db, memo: 'consulting/7/issue:1/KES', currency: 'KES');
      await entry(db, memo: 'consulting/7/pay:2/USD', currency: 'USD');
      // Same memo, another currency: a different key.
      await entry(db, memo: 'consulting/7/pay:2/USD', currency: 'EUR');
      expect(await rows(db, 'journal_entries'), hasLength(4));
      expect(await JournalRepository(db).unbalanced(), isEmpty);
    });

    test('an exact duplicate is refused, nothing half written', () async {
      await entry(db, memo: 'consulting/7/issue:1/USD', currency: 'USD');
      await expectLater(
        db.transaction(
          () => entry(db, memo: 'consulting/7/issue:1/USD', currency: 'USD'),
        ),
        throwsA(isA<SqliteException>()),
      );
      expect(await rows(db, 'journal_entries'), hasLength(1));
      expect(await rows(db, 'postings'), hasLength(2));
    });

    test('a reversed entry can be posted again', () async {
      final a = await entry(
        db,
        memo: 'consulting/7/issue:1/USD',
        currency: 'USD',
      );
      await entry(
        db,
        memo: 'consulting/7/issue:1/USD',
        currency: 'USD',
        reverses: a,
      );
      await entry(
        db,
        memo: 'consulting/7/issue:1/USD',
        currency: 'USD',
        amount: 175000,
      );
      expect(await rows(db, 'journal_entries'), hasLength(3));
    });

    test('reposting is idempotent', () async {
      final bank = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Sample bank',
              type: AccountType.bank,
              openingDate: DateTime.utc(2026),
            ),
          );
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: bank,
              occurredAt: DateTime.utc(2026, 3, 2),
              amountMinor: 500000,
              direction: TransactionDirection.inflow,
              source: TransactionSource.manual,
            ),
          );
      final journal = JournalRepository(db);
      await journal.rebuild();
      final first = await rows(db, 'journal_entries');
      await journal.rebuild();
      expect(await rows(db, 'journal_entries'), first);
    });
  });
}
