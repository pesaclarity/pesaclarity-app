// Version 99: the correction trail (audits B7, B9, B11). One new table,
// empty on upgrade: past acts cannot be rebuilt, so none are made up.
// Accounts with corrections post again at the next sync, as a confirmed
// gap now names its correction; nothing stored changes. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';

import '../domain/fixtures.dart';

/// Takes a current file back to version 98.
const v99Downgrades = [
  'DROP INDEX IF EXISTS correction_trail_transaction',
  'DROP TABLE IF EXISTS correction_trail',
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v99'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<(AppDatabase, int, int)> version98(File file) async {
    final db = AppDatabase(NativeDatabase(file));
    Future<int> account(String name, AccountType type) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: type,
            openingDate: eat(2026, 11, 1),
          ),
        );
    final mpesa = await account('M-Pesa', AccountType.mpesa);
    final bank = await account('Sample bank', AccountType.bank);
    for (final (id, kind) in [
      (mpesa, TransactionKind.correction),
      (bank, TransactionKind.till),
    ]) {
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: id,
              occurredAt: eat(2026, 11, 10),
              amountMinor: kes(400),
              direction: TransactionDirection.inflow,
              kind: Value(kind),
              source: TransactionSource.manual,
              balanceAfterMinor: Value(kes(400)),
            ),
          );
    }
    return (db, mpesa, bank);
  }

  test(
    'a version-98 file gains an empty trail; corrections post again',
    () async {
      final file = File('${dir.path}/old.sqlite');
      var (db, mpesa, _) = await version98(file);
      for (final s in v99Downgrades) {
        await db.customStatement(s);
      }
      await db.customStatement('DELETE FROM journal_dirty');
      final before = await db.customSelect('SELECT * FROM transactions').get();
      await db.customStatement('PRAGMA user_version = 98');
      await db.close();

      db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await db.select(db.correctionTrail).get(), isEmpty);
      final dirty = await db.customSelect('SELECT * FROM journal_dirty').get();
      expect([for (final r in dirty) r.data['account_id']], [mpesa]);
      final after = await db.customSelect('SELECT * FROM transactions').get();
      expect([for (final r in after) r.data], [for (final r in before) r.data]);
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.data.values.single, AppDatabase.latestSchemaVersion);
    },
  );

  test('running the step again keeps the trail as it is', () async {
    final file = File('${dir.path}/again.sqlite');
    var (db, mpesa, _) = await version98(file);
    await db
        .into(db.correctionTrail)
        .insert(
          CorrectionTrailCompanion.insert(
            transactionId: 1,
            accountId: mpesa,
            action: 'set_balance',
            at: eat(2026, 11, 10),
            occurredAt: eat(2026, 11, 10),
          ),
        );
    final before = await db
        .customSelect('SELECT * FROM correction_trail')
        .get();
    await db.customStatement('PRAGMA user_version = 98');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    final after = await db.customSelect('SELECT * FROM correction_trail').get();
    await db.close();
    expect([for (final r in after) r.data], [for (final r in before) r.data]);
  });
}
