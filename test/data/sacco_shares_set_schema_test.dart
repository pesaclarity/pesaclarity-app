// Version 96: a SACCO remembers when its shares were last set. One new
// nullable column; existing rows keep every value and get no date, so
// they read as set when the account opened. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';

import '../domain/fixtures.dart';

/// Takes a current file back to version 95.
const v96Downgrades = ['ALTER TABLE sacco_details DROP COLUMN shares_set_at'];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v96'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<AppDatabase> version95(File file) async {
    final db = AppDatabase(NativeDatabase(file));
    final id = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Mwangaza SACCO',
            type: AccountType.sacco,
            openingDate: eat(2026, 11, 1),
            openingBalanceMinor: Value(kes(60000)),
          ),
        );
    await db
        .into(db.saccoDetails)
        .insert(
          SaccoDetailsCompanion.insert(
            accountId: Value(id),
            paybill: const Value('400222'),
            sharesMinor: Value(kes(10000)),
          ),
        );
    return db;
  }

  test('a version-95 file gains the column, nothing else', () async {
    final file = File('${dir.path}/old.sqlite');
    var db = await version95(file);
    for (final s in v96Downgrades) {
      await db.customStatement(s);
    }
    final accounts = await db.customSelect('SELECT * FROM accounts').get();
    final before = await db.customSelect('SELECT * FROM sacco_details').get();
    await db.customStatement('PRAGMA user_version = 95');
    await db.close();

    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final after = await db.customSelect('SELECT * FROM sacco_details').get();
    expect(after, hasLength(1));
    expect(after.single.data['shares_set_at'], null);
    expect({...after.single.data}..remove('shares_set_at'), before.single.data);
    final accountsAfter = await db.customSelect('SELECT * FROM accounts').get();
    expect(
      [for (final r in accountsAfter) r.data],
      [for (final r in accounts) r.data],
    );
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.data.values.single, AppDatabase.latestSchemaVersion);
  });

  test(
    'upgrading a file that already has the column changes nothing',
    () async {
      final file = File('${dir.path}/new.sqlite');
      var db = await version95(file);
      final before = await db.customSelect('SELECT * FROM sacco_details').get();
      await db.customStatement('PRAGMA user_version = 95');
      await db.close();
      db = AppDatabase(NativeDatabase(file));
      final after = await db.customSelect('SELECT * FROM sacco_details').get();
      await db.close();
      expect([for (final r in after) r.data], [for (final r in before) r.data]);
    },
  );
}
