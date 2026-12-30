// Version 104 (audit FZ-1): reconciliation_items is rebuilt so Fuliza owed
// can have an open item, with what the person said. Every row is kept.
@Tags(['db'])
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// The table as version 101 to 103 made it: no `fuliza` subject, no
/// `stated_minor`.
String _version103Table(String current) {
  final old = current
      .replaceFirst(', \'borrowing\'', '')
      .replaceFirst(', \'fuliza\'', '')
      .replaceFirst('"stated_minor" INTEGER NULL, ', '');
  expect(old, isNot(current));
  expect(old, isNot(contains('fuliza')));
  expect(old, isNot(contains('stated_minor')));
  return old;
}

const _rows =
    'SELECT id, subject_kind, subject_id, from_at, to_at, '
    'to_observation_id, amount_minor, currency, status, resolution, '
    'resolved_by, journal_entry_id, reason, created_at, resolved_at '
    'FROM reconciliation_items ORDER BY id';

const _tableSql =
    "SELECT sql FROM sqlite_master WHERE type = 'table' AND "
    "name = 'reconciliation_items'";

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('fuliza_items');
    file = File('${dir.path}/space.sqlite');
    // Made new, then taken back to version 103's table with two items.
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final s = raw.sqlite3.open(file.path);
    final current = s.select(_tableSql).first['sql'] as String;
    s
      ..execute('PRAGMA foreign_keys = OFF')
      ..execute('DROP TABLE reconciliation_items')
      ..execute(_version103Table(current))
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
        'amount_minor, currency, status, resolution, resolved_by, '
        "created_at, resolved_at) VALUES ('debt', 2, 50, -5000, 'KES', "
        "'resolved', 'correction', 'person', 50, 60)",
      )
      ..execute('PRAGMA user_version = 103')
      ..close();
  });

  tearDown(() => dir.delete(recursive: true));

  test('version 104 keeps every item and allows a Fuliza item', () async {
    final before = raw.sqlite3.open(file.path);
    final rows = before.select(_rows).map((r) => r.values).toList();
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
    expect(s.select(_rows).map((r) => r.values).toList(), rows);
    expect(
      s
          .select('SELECT stated_minor FROM reconciliation_items')
          .map((r) => r.values.first),
      everyElement(isNull),
    );
    expect(
      s.select(
        "SELECT 1 FROM sqlite_master WHERE type = 'index' AND "
        "name = 'reconciliation_items_subject'",
      ),
      hasLength(1),
    );
    // The triggers on transactions that write to the table still stand.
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
      "amount_minor, currency, stated_minor, created_at) VALUES ('fuliza', "
      "1, 200, -2020, 'KES', 0, 200)",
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
    var db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final first = raw.sqlite3.open(file.path);
    final rows = first.select(_rows).map((r) => r.values).toList();
    final sql = first.select(_tableSql).first['sql'];
    first
      ..execute('PRAGMA user_version = 103')
      ..close();

    db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final again = raw.sqlite3.open(file.path);
    addTearDown(again.close);
    expect(
      again.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(again.select(_rows).map((r) => r.values).toList(), rows);
    expect(again.select(_tableSql).first['sql'], sql);
  });

  test('a step that fails leaves the file at version 103 with its items; '
      'a run after succeeds', () async {
    final before = raw.sqlite3.open(file.path);
    final rows = before.select(_rows).map((r) => r.values).toList();
    final sql = before.select(_tableSql).first['sql'];
    // The rebuild's copy table already taken: the step fails part way.
    before
      ..execute('CREATE TABLE tmp_for_copy_reconciliation_items (x INTEGER)')
      ..close();

    final failed = AppDatabase(NativeDatabase(file));
    await expectLater(failed.customSelect('SELECT 1').get(), throwsA(anything));
    await failed.close();

    final check = raw.sqlite3.open(file.path);
    expect(check.select('PRAGMA user_version').first.values.first, 103);
    expect(check.select(_rows).map((r) => r.values).toList(), rows);
    expect(check.select(_tableSql).first['sql'], sql);
    check
      ..execute('DROP TABLE tmp_for_copy_reconciliation_items')
      ..close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    final after = raw.sqlite3.open(file.path);
    addTearDown(after.close);
    expect(
      after.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(after.select(_rows).map((r) => r.values).toList(), rows);
  });
}
