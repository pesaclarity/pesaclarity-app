// Version 109 (Phase 1, S3; decision D-10): payments placed on bills. A
// new table; nothing stored changes.
@Tags(['db'])
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// What takes the current schema back to version 108 ([downgradesTo]).
const v109Downgrades = <String>['DROP TABLE IF EXISTS bill_allocations'];

const _plan =
    'SELECT id, recurring_id, due_on, amount_minor, paid_on, status, '
    'matched_transaction_id, undone_at FROM plan_payments ORDER BY id';

const _tableSql =
    "SELECT sql FROM sqlite_master WHERE name = 'bill_allocations' OR "
    "name LIKE 'bill_allocations_%' ORDER BY name";

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('bill_allocations');
    file = File('${dir.path}/space.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final s = raw.sqlite3.open(file.path);
    s
      ..execute(
        'INSERT INTO recurring (name, amount_minor, frequency, start_date) '
        "VALUES ('Water', 100000, 'monthly', 0)",
      )
      ..execute(
        'INSERT INTO plan_payments (recurring_id, due_on, amount_minor, '
        'paid_on, status, created_at) VALUES (1, 100, 100000, 100, '
        "'waiting', 100)",
      );
    for (final d in v109Downgrades) {
      s.execute(d);
    }
    s
      ..execute('PRAGMA user_version = 108')
      ..close();
  });

  tearDown(() => dir.delete(recursive: true));

  List<List<Object?>> all(raw.Database s, String sql) =>
      s.select(sql).map((r) => r.values).toList();

  Future<void> open() async {
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
  }

  test('version 109 adds bill_allocations and keeps every row', () async {
    final before = raw.sqlite3.open(file.path);
    final plan = all(before, _plan);
    before.close();
    await open();
    final s = raw.sqlite3.open(file.path);
    addTearDown(s.close);
    expect(
      s.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(all(s, _plan), plan);
    expect(all(s, _tableSql), hasLength(4));
    expect(s.select('SELECT * FROM bill_allocations'), isEmpty);
    expect(s.select('PRAGMA foreign_key_check'), isEmpty);
    expect(s.select('PRAGMA integrity_check').first.values.first, 'ok');
  });

  test('running the step again changes nothing (idempotent)', () async {
    await open();
    final first = raw.sqlite3.open(file.path);
    final sql = all(first, _tableSql);
    final plan = all(first, _plan);
    first
      ..execute('PRAGMA user_version = 108')
      ..close();
    await open();
    final again = raw.sqlite3.open(file.path);
    addTearDown(again.close);
    expect(all(again, _tableSql), sql);
    expect(all(again, _plan), plan);
    expect(
      again.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
  });

  test('a step that fails leaves version 108 with its rows', () async {
    final before = raw.sqlite3.open(file.path);
    final plan = all(before, _plan);
    // A view already has the table's name: the step fails.
    before
      ..execute('CREATE VIEW bill_allocations AS SELECT 1 AS x')
      ..close();
    final failed = AppDatabase(NativeDatabase(file));
    await expectLater(failed.customSelect('SELECT 1').get(), throwsA(anything));
    await failed.close();
    final check = raw.sqlite3.open(file.path);
    expect(check.select('PRAGMA user_version').first.values.first, 108);
    expect(all(check, _plan), plan);
    expect(
      check.select(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND "
        "name = 'bill_allocations'",
      ),
      isEmpty,
    );
    check
      ..execute('DROP VIEW bill_allocations')
      ..close();
    await open();
    final ok = raw.sqlite3.open(file.path);
    addTearDown(ok.close);
    expect(all(ok, _tableSql), hasLength(4));
  });
}
