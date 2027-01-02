// Version 112 (Phase 2; D-15, D-17, D-19): budget_items gains paid_on,
// review_items account_id and reconciliation_exceptions observation_id.
// Columns are added, null on every row; nothing else changes.
@Tags(['db'])
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// What takes the current schema back to version 111 ([downgradesTo]).
const v112Downgrades = <String>[
  'ALTER TABLE budget_items DROP COLUMN paid_on',
  'ALTER TABLE review_items DROP COLUMN account_id',
  'ALTER TABLE reconciliation_exceptions DROP COLUMN observation_id',
];

const _items =
    'SELECT id, month, name, amount_minor, kind, is_paid FROM budget_items '
    'ORDER BY id';
const _waiting =
    'SELECT id, institution_id, sender, received_at, message_hash, body, '
    'reason FROM review_items ORDER BY id';
const _answers =
    'SELECT id, account_id, period_start, period_end, gap_minor, status, '
    'reason FROM reconciliation_exceptions ORDER BY id';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('phase_2_columns');
    file = File('${dir.path}/space.sqlite');
    // Made new, then taken back to version 111 with a row in each table.
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final s = raw.sqlite3.open(file.path)..execute('PRAGMA foreign_keys = OFF');
    for (final sql in v112Downgrades) {
      s.execute(sql);
    }
    s
      ..execute(
        'INSERT INTO budget_items (month, name, amount_minor, kind, is_paid) '
        "VALUES (202611, 'School trip', 500000, 'oneOff', 1), "
        "(202612, 'Gift', 200000, 'oneOff', 0)",
      )
      ..execute(
        'INSERT INTO accounts (name, type, institution_id, currency, '
        "opening_balance_minor, opening_date) VALUES ('M-Pesa', "
        "'mobileMoney', 'mpesa', 'KES', 0, 100)",
      )
      ..execute(
        'INSERT INTO review_items (institution_id, sender, received_at, '
        "message_hash, body, reason) VALUES ('mpesa', 'MPESA', 200, 'h1', "
        "'Sample offer text', 'unread')",
      )
      ..execute(
        'INSERT INTO reconciliation_exceptions (account_id, found_at, '
        'period_start, period_end, expected_minor, actual_minor, gap_minor, '
        'currency, status, reason) VALUES (1, 300, 100, 200, 1000, 900, '
        "-100, 'KES', 'written_off', 'Sample reason')",
      )
      ..execute('PRAGMA user_version = 111')
      ..close();
  });

  tearDown(() => dir.delete(recursive: true));

  List<List<Object?>> all(raw.Database s, String sql) =>
      s.select(sql).map((r) => r.values).toList();

  test('version 112 adds the three columns, null on every row, and keeps '
      'every row', () async {
    final before = raw.sqlite3.open(file.path);
    final items = all(before, _items);
    final waiting = all(before, _waiting);
    final answers = all(before, _answers);
    before.close();
    expect((items.length, waiting.length, answers.length), (2, 1, 1));

    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();

    final s = raw.sqlite3.open(file.path);
    addTearDown(s.close);
    expect(
      s.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(all(s, _items), items);
    expect(all(s, _waiting), waiting);
    expect(all(s, _answers), answers);
    // A one-off ticked before has no day: it counts on its month's last.
    expect(all(s, 'SELECT paid_on FROM budget_items'), [
      [null],
      [null],
    ]);
    // A message waiting from before has no line.
    expect(all(s, 'SELECT account_id FROM review_items'), [
      [null],
    ]);
    expect(all(s, 'SELECT observation_id FROM reconciliation_exceptions'), [
      [null],
    ]);
  });

  test('version 112 runs again safely', () async {
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final s = raw.sqlite3.open(file.path)..execute('PRAGMA user_version = 111');
    s.close();
    final again = AppDatabase(NativeDatabase(file));
    addTearDown(again.close);
    await again.customSelect('SELECT 1').get();
    expect((await again.select(again.budgetItems).get()).map((i) => i.paidOn), [
      null,
      null,
    ]);
  });
}
