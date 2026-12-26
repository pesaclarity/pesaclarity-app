// Phase D, D8 (DB-37, E5), version 103: each transaction's checkpoint
// balance is also an observation of its account, kept in step with the
// columns, which stay and are still what the journal and the balance check
// read. Nothing moves: the expected difference is none. Synthetic data.
//
// M-Pesa: 1,000 out on 3 Nov leaves 9,000 (printed); 500 out on 4 Nov
// leaves 8,500 (read while checking the message); 200 out on 5 Nov prints
// nothing.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import 'old_schema.dart';

Future<List<int>> _seed(AppDatabase db) async {
  final mpesa = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingBalanceMinor: const Value(1000000),
          openingDate: DateTime.utc(2026, 11),
        ),
      );
  Future<int> out(int day, int minor, {int? printed, int? read}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: DateTime.utc(2026, 11, day, 9),
          amountMinor: minor,
          direction: TransactionDirection.outflow,
          source: TransactionSource.sms,
          balanceAfterMinor: Value(printed),
          claimedBalanceMinor: Value(read),
        ),
      );
  return [
    await out(3, 100000, printed: 900000),
    await out(4, 50000, read: 850000),
    await out(5, 20000),
  ];
}

/// The accounts' observations: (transaction, kind, at, balance, currency).
Future<List<String>> _observed(AppDatabase db) async => [
  for (final r
      in await db
          .customSelect(
            'SELECT transaction_id, kind, at, balance_minor, currency FROM '
            'balance_observations WHERE account_id IS NOT NULL ORDER BY '
            'transaction_id, kind',
          )
          .get())
    r.data.values.join(' '),
];

String _row(int t, String kind, int day, int minor) =>
    '$t $kind ${DateTime.utc(2026, 11, day, 9).millisecondsSinceEpoch ~/ 1000}'
    ' $minor KES';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test(
    'each checkpoint is an observation of its account, kept in step',
    () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final [a, b, c] = await _seed(db);
      expect(await _observed(db), [
        _row(a, 'message', 3, 900000),
        _row(b, 'typed', 4, 850000),
      ]);
      // The checkpoint corrected, and one added: the observations follow.
      await db.customStatement(
        'UPDATE transactions SET balance_after_minor = 890000 WHERE id = ?',
        [a],
      );
      await db.customStatement(
        'UPDATE transactions SET balance_after_minor = 830000 WHERE id = ?',
        [c],
      );
      expect(await _observed(db), [
        _row(a, 'message', 3, 890000),
        _row(b, 'typed', 4, 850000),
        _row(c, 'message', 5, 830000),
      ]);
      // A transaction that goes takes its observations with it.
      await db.customStatement('DELETE FROM transactions WHERE id = ?', [b]);
      expect(await _observed(db), [
        _row(a, 'message', 3, 890000),
        _row(c, 'message', 5, 830000),
      ]);
    },
  );

  group('the version 103 step', () {
    late Directory dir;
    late File file;
    late List<String> before;
    late Object balances;
    setUp(() async {
      dir = Directory.systemTemp.createTempSync('v103_d8');
      file = File('${dir.path}/space.sqlite');
      final db = AppDatabase(NativeDatabase(file));
      await _seed(db);
      before = await _observed(db);
      final journal = JournalRepository(db);
      await journal.sync();
      balances = (await journal.balances()).toString();
      await takeBack(db, 102);
      await db.close();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('a version-102 file gets the same observations; the journal is as '
        'before (expected difference: none)', () async {
      final s = raw.sqlite3.open(file.path);
      expect(
        s
            .select(
              'SELECT count(*) AS n FROM balance_observations WHERE '
              'account_id IS NOT NULL',
            )
            .first['n'],
        0,
      );
      s.close();
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await _observed(db), before);
      final journal = JournalRepository(db);
      await journal.sync();
      expect((await journal.balances()).toString(), balances);
    });

    test('running the step again changes nothing (idempotent)', () async {
      var db = AppDatabase(NativeDatabase(file));
      final first = await db.select(db.balanceObservations).get();
      await db.customStatement('PRAGMA user_version = 102');
      await db.close();
      db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await db.select(db.balanceObservations).get(), first);
    });

    test('a step that fails part way leaves the file at version 102; a run '
        'after succeeds', () async {
      final s = raw.sqlite3.open(file.path);
      s.execute(
        'CREATE TRIGGER fail_once BEFORE INSERT ON balance_observations '
        "WHEN NEW.kind = 'typed' BEGIN SELECT RAISE(ABORT, 'injected'); END",
      );
      s.close();
      final failed = AppDatabase(NativeDatabase(file));
      await expectLater(
        failed.customSelect('SELECT 1').get(),
        throwsA(anything),
      );
      await failed.close();
      final check = raw.sqlite3.open(file.path);
      expect(check.select('PRAGMA user_version').first.values.first, 102);
      expect(
        check
            .select('SELECT count(*) AS n FROM balance_observations')
            .first['n'],
        0,
      );
      check
        ..execute('DROP TRIGGER fail_once')
        ..close();
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await _observed(db), before);
    });
  });
}
