// Version 108 (Phase 1, NW-1 to NW-3; decision D-4): debts gain
// account_id, the account a debt is owed on; reconciliation_items is
// rebuilt so borrowing no debt holds can have an item. Every row is kept.
@Tags(['db'])
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// What takes the current schema back to version 107 ([downgradesTo]).
/// The wider rule on reconciliation_items stays: an older app reads it.
const v108Downgrades = <String>['ALTER TABLE debts DROP COLUMN account_id'];

/// The table as version 104 to 107 made it: no `borrowing` subject.
String _version107Table(String current) {
  final old = current.replaceFirst(", 'borrowing'", '');
  expect(old, isNot(current));
  return old;
}

const _items =
    'SELECT id, subject_kind, subject_id, from_at, to_at, '
    'to_observation_id, amount_minor, currency, stated_minor, status, '
    'resolution, resolved_by, journal_entry_id, reason, created_at, '
    'resolved_at FROM reconciliation_items ORDER BY id';

const _debts =
    'SELECT id, lender, type, currency, starting_balance_minor, '
    'balance_minor FROM debts ORDER BY id';

const _tableSql =
    "SELECT sql FROM sqlite_master WHERE type = 'table' AND "
    "name = 'reconciliation_items'";

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('borrowing_items');
    file = File('${dir.path}/space.sqlite');
    // Made new, then taken back to version 107 with items and debts.
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final s = raw.sqlite3.open(file.path);
    final current = s.select(_tableSql).first['sql'] as String;
    s
      ..execute('PRAGMA foreign_keys = OFF')
      ..execute('DROP TABLE reconciliation_items')
      ..execute(_version107Table(current))
      ..execute(
        'CREATE UNIQUE INDEX reconciliation_items_subject ON '
        'reconciliation_items (subject_kind, subject_id, to_at)',
      )
      ..execute(
        'INSERT INTO reconciliation_items (subject_kind, subject_id, to_at, '
        "amount_minor, currency, created_at) VALUES ('account', 1, 100, "
        "200000, 'KES', 100)",
      )
      ..execute(
        'INSERT INTO reconciliation_items (subject_kind, subject_id, to_at, '
        'amount_minor, currency, stated_minor, created_at) VALUES '
        "('fuliza', 1, 150, -2020, 'KES', 0, 150)",
      )
      ..execute(
        'INSERT INTO reconciliation_items (subject_kind, subject_id, to_at, '
        'amount_minor, currency, status, resolution, resolved_by, '
        "created_at, resolved_at) VALUES ('debt', 2, 50, -5000, 'KES', "
        "'resolved', 'correction', 'person', 50, 60)",
      )
      ..execute(
        'INSERT INTO debts (lender, type, currency, starting_balance_minor) '
        "VALUES ('Sample Bank', 'bank', 'KES', 5000000)",
      )
      ..execute(
        'INSERT INTO debts (lender, type, currency, starting_balance_minor, '
        "is_formal) VALUES ('A friend', 'family', 'KES', 300000, 0)",
      )
      ..execute(v108Downgrades.single)
      ..execute('PRAGMA user_version = 107')
      ..close();
  });

  tearDown(() => dir.delete(recursive: true));

  Future<void> open() async {
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
  }

  List<List<Object?>> all(raw.Database s, String sql) =>
      s.select(sql).map((r) => r.values).toList();

  test('version 108 keeps every row and allows a borrowing item', () async {
    final before = raw.sqlite3.open(file.path);
    final items = all(before, _items);
    final debts = all(before, _debts);
    before.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();

    final s = raw.sqlite3.open(file.path);
    addTearDown(s.close);
    expect(
      s.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(all(s, _items), items);
    expect(all(s, _debts), debts);
    // No debt is linked to an account by the upgrade.
    expect(
      s.select('SELECT account_id FROM debts').map((r) => r.values.first),
      everyElement(isNull),
    );
    expect(
      s.select(
        "SELECT 1 FROM sqlite_master WHERE type = 'index' AND "
        "name = 'reconciliation_items_subject'",
      ),
      hasLength(1),
    );
    expect(
      s.select(
        "SELECT 1 FROM sqlite_master WHERE type = 'trigger' AND "
        "name = 'balance_observations_transaction_gone'",
      ),
      hasLength(1),
    );
    expect(s.select('PRAGMA foreign_key_check'), isEmpty);
    expect(s.select('PRAGMA integrity_check').first.values.first, 'ok');

    await db.customStatement(
      'INSERT INTO reconciliation_items (subject_kind, subject_id, to_at, '
      'amount_minor, currency, status, reason, created_at, resolved_at) '
      "VALUES ('borrowing', 9, 200, 3000000, 'KES', 'dismissed', "
      "'not_borrowed', 200, 200)",
    );
    await expectLater(
      db.customStatement(
        'INSERT INTO reconciliation_items (subject_kind, subject_id, to_at, '
        "amount_minor, currency, created_at) VALUES ('wallet', 1, 300, 1, "
        "'KES', 300)",
      ),
      throwsA(anything),
    );
  });

  test('running the step again changes nothing (idempotent)', () async {
    await open();
    final first = raw.sqlite3.open(file.path);
    final items = all(first, _items);
    final debts = all(first, _debts);
    final sql = first.select(_tableSql).first['sql'];
    first
      ..execute('PRAGMA user_version = 107')
      ..close();

    await open();
    final again = raw.sqlite3.open(file.path);
    addTearDown(again.close);
    expect(
      again.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(all(again, _items), items);
    expect(all(again, _debts), debts);
    expect(again.select(_tableSql).first['sql'], sql);
  });

  test('a step that fails leaves the file at version 107 with its rows; '
      'a run after succeeds', () async {
    final before = raw.sqlite3.open(file.path);
    final items = all(before, _items);
    final debts = all(before, _debts);
    final sql = before.select(_tableSql).first['sql'];
    // The rebuild's copy table already taken: the step fails part way.
    before
      ..execute('CREATE TABLE tmp_for_copy_reconciliation_items (x INTEGER)')
      ..close();

    final failed = AppDatabase(NativeDatabase(file));
    await expectLater(failed.customSelect('SELECT 1').get(), throwsA(anything));
    await failed.close();

    final check = raw.sqlite3.open(file.path);
    expect(check.select('PRAGMA user_version').first.values.first, 107);
    expect(all(check, _items), items);
    expect(all(check, _debts), debts);
    expect(check.select(_tableSql).first['sql'], sql);
    expect(
      check.select(
        "SELECT 1 FROM pragma_table_info('debts') WHERE name = 'account_id'",
      ),
      isEmpty,
      reason: 'the column added first is rolled back too',
    );
    check
      ..execute('DROP TABLE tmp_for_copy_reconciliation_items')
      ..close();

    await open();
    final after = raw.sqlite3.open(file.path);
    addTearDown(after.close);
    expect(
      after.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(all(after, _items), items);
    expect(all(after, _debts), debts);
  });
}
