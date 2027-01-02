// Version 106 (Phase 1, FX-3; decision D-4): postings gain
// functional_minor, a consulting line's functional value kept exactly.
// One column added; every posting and its rate in millionths stay as they
// were.
@Tags(['db'])
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// What takes the current schema back to version 105 ([downgradesTo]).
const v106Downgrades = <String>[
  'ALTER TABLE postings DROP COLUMN functional_minor',
];

const _rows =
    'SELECT id, entry_id, account, amount_minor, currency, rate_micros '
    'FROM postings ORDER BY id';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('functional_minor');
    file = File('${dir.path}/space.sqlite');
    // Made new, then taken back to version 105: no functional column.
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final s = raw.sqlite3.open(file.path);
    s
      ..execute(
        'INSERT INTO journal_entries (occurred_at, source_kind, source_id, '
        "memo, recorded_at) VALUES (100, 'consulting', 7, "
        "'invoice/7/issue/USD', 100)",
      )
      ..execute(
        'INSERT INTO postings (entry_id, account, amount_minor, currency, '
        "rate_micros) VALUES (1, 'clientsOwe', 100000, 'USD', 129202500)",
      )
      ..execute(
        'INSERT INTO postings (entry_id, account, amount_minor, currency, '
        "rate_micros) VALUES (1, 'income', -100000, 'USD', 129202500)",
      )
      ..execute('ALTER TABLE postings DROP COLUMN functional_minor')
      ..execute('PRAGMA user_version = 105')
      ..close();
  });

  tearDown(() => dir.delete(recursive: true));

  Future<void> open() async {
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
  }

  List<List<Object?>> column(raw.Database s) => s
      .select(
        "SELECT name FROM pragma_table_info('postings') "
        "WHERE name = 'functional_minor'",
      )
      .map((r) => r.values)
      .toList();

  test('version 106 adds the column and changes no row', () async {
    final before = raw.sqlite3.open(file.path);
    final rows = before.select(_rows).map((r) => r.values).toList();
    expect(column(before), isEmpty);
    before.close();

    await open();

    final s = raw.sqlite3.open(file.path);
    addTearDown(s.close);
    expect(
      s.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(column(s), [
      ['functional_minor'],
    ]);
    expect(s.select(_rows).map((r) => r.values).toList(), rows);
    // Nothing is backfilled: postings kept before 106 read as before.
    expect(
      s.select('SELECT functional_minor FROM postings').expand((r) => r.values),
      everyElement(isNull),
    );
    expect(s.select('PRAGMA foreign_key_check'), isEmpty);
    expect(s.select('PRAGMA integrity_check').first.values.first, 'ok');
  });

  test('running it again changes nothing', () async {
    await open();
    final s = raw.sqlite3.open(file.path);
    final rows = s.select(_rows).map((r) => r.values).toList();
    s
      ..execute('PRAGMA user_version = 105')
      ..close();

    await open();

    final again = raw.sqlite3.open(file.path);
    addTearDown(again.close);
    expect(column(again), [
      ['functional_minor'],
    ]);
    expect(again.select(_rows).map((r) => r.values).toList(), rows);
  });
}
