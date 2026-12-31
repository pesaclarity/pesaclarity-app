// Version 114 (D-29): space_moves created, account_owners gains placement
// (`placed` on every row kept before).
@Tags(['db'])
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// What takes the current schema back to version 113 ([downgradesTo]).
const v114Downgrades = <String>[
  'DROP TABLE IF EXISTS space_moves',
  'ALTER TABLE account_owners DROP COLUMN placement',
];

const _owners =
    'SELECT id, identity_kind, identity_value, state, space_id, source, '
    'confirmed_at, created_at FROM account_owners ORDER BY id';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hardening_schema');
    file = File('${dir.path}/space.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final s = raw.sqlite3.open(file.path)..execute('PRAGMA foreign_keys = OFF');
    for (final sql in v114Downgrades) {
      s.execute(sql);
    }
    s
      ..execute(
        'INSERT INTO account_owners (identity_kind, identity_value, state, '
        "space_id, source, confirmed_at, created_at) VALUES ('till', "
        "'500100', 'exclusive', 'shop', 'user', 100, 100), ('product', "
        "'ziidi', 'unassigned', NULL, 'inferred', NULL, 200)",
      )
      ..execute('PRAGMA user_version = 113')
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

  test('version 114 adds the table and column and keeps every owner', () async {
    final before = raw.sqlite3.open(file.path);
    final owners = all(before, _owners);
    before.close();
    expect(owners, hasLength(2));

    await open();

    final s = raw.sqlite3.open(file.path);
    addTearDown(s.close);
    expect(
      s.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(all(s, _owners), owners);
    expect(all(s, 'SELECT placement FROM account_owners ORDER BY id'), [
      ['placed'],
      ['placed'],
    ]);
    expect(all(s, 'SELECT COUNT(*) FROM space_moves'), [
      [0],
    ]);
  });

  test('version 114 runs again safely', () async {
    await open();
    raw.sqlite3.open(file.path)
      ..execute('PRAGMA user_version = 113')
      ..close();
    await open();
    final s = raw.sqlite3.open(file.path);
    addTearDown(s.close);
    expect(all(s, 'SELECT COUNT(*) FROM account_owners'), [
      [2],
    ]);
  });

  test('the new table and column refuse values outside their lists', () async {
    await open();
    final s = raw.sqlite3.open(file.path);
    addTearDown(s.close);
    void refused(String sql) => expect(
      () => s.execute(sql),
      throwsA(isA<raw.SqliteException>()),
      reason: sql,
    );
    refused("UPDATE account_owners SET placement = 'maybe'");
    const insert =
        'INSERT INTO space_moves (operation_id, kind, source_space_id, '
        'source_transaction_id, amount_minor, occurred_at, state, '
        'created_at, updated_at) VALUES ';
    refused("$insert('a', 'teleport', 'personal', 1, 100, 1, 'copied', 1, 1)");
    refused("$insert('b', 'switch_away', 'personal', 1, 100, 1, 'done', 1, 1)");
    s.execute(
      "$insert('c', 'switch_away', 'personal', 1, 100, 1, 'copied', 1, 1)",
    );
    refused(
      "$insert('c', 'switch_back', 'personal', 2, 100, 1, 'copied', 1, 1)",
    );
  });
}
