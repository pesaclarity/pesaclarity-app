// Version 105 (Phase 1, FX-1; decision D-4): transactions gain fx_rate_num
// and fx_rate_den, the rate a person got kept exactly. Two columns added;
// every row and its rate in millionths stay as they were.
@Tags(['db'])
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// What takes the current schema back to version 104 ([downgradesTo]).
const v105Downgrades = <String>[
  'ALTER TABLE transactions DROP COLUMN fx_rate_num',
  'ALTER TABLE transactions DROP COLUMN fx_rate_den',
];

const _rows =
    'SELECT id, account_id, amount_minor, currency, fx_rate_micros, '
    'fx_rate_currency FROM transactions ORDER BY id';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('fx_rate_exact');
    file = File('${dir.path}/space.sqlite');
    // Made new, then taken back to version 104: no exact rate columns.
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final s = raw.sqlite3.open(file.path);
    s
      ..execute(
        "INSERT INTO accounts (name, type, opening_date) VALUES ('KCB', "
        "'bank', 1)",
      )
      ..execute(
        'INSERT INTO transactions (account_id, occurred_at, amount_minor, '
        'direction, fee_minor, currency, fx_rate_micros, fx_rate_currency, '
        'source, hidden_from_totals) VALUES (1, 100, 100000, '
        "'outflow', 0, 'USD', 7692, 'KES', 'sms', 0)",
      )
      ..execute(
        'INSERT INTO transactions (account_id, occurred_at, amount_minor, '
        'direction, fee_minor, currency, source, hidden_from_totals) '
        "VALUES (1, 200, 50000, 'inflow', 0, 'KES', 'manual', 0)",
      )
      ..execute('ALTER TABLE transactions DROP COLUMN fx_rate_num')
      ..execute('ALTER TABLE transactions DROP COLUMN fx_rate_den')
      ..execute('PRAGMA user_version = 104')
      ..close();
  });

  tearDown(() => dir.delete(recursive: true));

  Future<void> open() async {
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
  }

  List<List<Object?>> columns(raw.Database s) => s
      .select(
        "SELECT name FROM pragma_table_info('transactions') "
        "WHERE name IN ('fx_rate_num', 'fx_rate_den') ORDER BY name",
      )
      .map((r) => r.values)
      .toList();

  test('version 105 adds the two columns and changes no row', () async {
    final before = raw.sqlite3.open(file.path);
    final rows = before.select(_rows).map((r) => r.values).toList();
    expect(columns(before), isEmpty);
    before.close();

    await open();

    final s = raw.sqlite3.open(file.path);
    addTearDown(s.close);
    expect(
      s.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(columns(s), [
      ['fx_rate_den'],
      ['fx_rate_num'],
    ]);
    expect(s.select(_rows).map((r) => r.values).toList(), rows);
    // Nothing is backfilled: rows kept before 105 read as before.
    expect(
      s
          .select('SELECT fx_rate_num, fx_rate_den FROM transactions')
          .expand((r) => r.values),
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
      ..execute('PRAGMA user_version = 104')
      ..close();

    await open();

    final again = raw.sqlite3.open(file.path);
    addTearDown(again.close);
    expect(
      again.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(columns(again), hasLength(2));
    expect(again.select(_rows).map((r) => r.values).toList(), rows);
  });
}
