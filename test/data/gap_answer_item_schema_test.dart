// Version 98: a gap's answer belongs to its journal item, the transaction
// whose balance the gap is in (audit B13). One new nullable column, filled
// for the answers kept so far from the end of their window; every other
// value stays as it was. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';

import '../domain/fixtures.dart';

/// Takes a current file back to version 97.
const v98Downgrades = [
  'ALTER TABLE reconciliation_exceptions DROP COLUMN checkpoint_id',
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v98'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<(AppDatabase, int)> version97(File file) async {
    final db = AppDatabase(NativeDatabase(file));
    final bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample bank',
            type: AccountType.bank,
            openingDate: eat(2026, 9, 1),
          ),
        );
    Future<int> tx(DateTime at, {int? balance}) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: bank,
            occurredAt: at,
            amountMinor: kes(100),
            direction: TransactionDirection.outflow,
            source: TransactionSource.sms,
            balanceAfterMinor: Value(balance),
          ),
        );
    await tx(eat(2026, 9, 5), balance: kes(9900));
    // Same moment, no balance: never the answer's item.
    await tx(eat(2026, 10, 1));
    final checkpoint = await tx(eat(2026, 10, 1), balance: kes(14800));
    Future<void> answer(DateTime from, DateTime to, String status) => db
        .into(db.reconciliationExceptions)
        .insert(
          ReconciliationExceptionsCompanion.insert(
            accountId: bank,
            foundAt: eat(2026, 10, 2),
            periodStart: from,
            periodEnd: to,
            expectedMinor: kes(9800),
            actualMinor: kes(14800),
            gapMinor: kes(5000),
            currency: 'KES',
            status: Value(status),
            reason: const Value('Waiting for the statement'),
          ),
        );
    await answer(eat(2026, 9, 5), eat(2026, 10, 1), 'open');
    // A window ending where no balance was reported keeps no item.
    await answer(eat(2026, 9, 5), eat(2026, 10, 3), 'written_off');
    return (db, checkpoint);
  }

  test('a version-97 file gains the column, filled from the window', () async {
    final file = File('${dir.path}/old.sqlite');
    var (db, checkpoint) = await version97(file);
    for (final s in v98Downgrades) {
      await db.customStatement(s);
    }
    const order = 'SELECT * FROM reconciliation_exceptions ORDER BY id';
    final before = await db.customSelect(order).get();
    final txBefore = await db.customSelect('SELECT * FROM transactions').get();
    await db.customStatement('PRAGMA user_version = 97');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final after = await db.customSelect(order).get();
    expect(
      [for (final r in after) r.data['checkpoint_id']],
      [checkpoint, null],
    );
    expect(
      [
        for (final r in after) {...r.data}..remove('checkpoint_id'),
      ],
      [for (final r in before) r.data],
    );
    final txAfter = await db.customSelect('SELECT * FROM transactions').get();
    expect(
      [for (final r in txAfter) r.data],
      [for (final r in txBefore) r.data],
    );
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.data.values.single, AppDatabase.latestSchemaVersion);
  });

  test('running the step again changes nothing', () async {
    final file = File('${dir.path}/again.sqlite');
    var (db, checkpoint) = await version97(file);
    const order = 'SELECT * FROM reconciliation_exceptions ORDER BY id';
    await db.customStatement('PRAGMA user_version = 97');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    final once = await db.customSelect(order).get();
    expect([for (final r in once) r.data['checkpoint_id']], [checkpoint, null]);
    await db.customStatement('PRAGMA user_version = 97');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    final twice = await db.customSelect(order).get();
    await db.close();
    expect([for (final r in twice) r.data], [for (final r in once) r.data]);
  });
}
