// Phase 1, FX-7: fx_snapshots keeps a rate typed the other way round as
// typed. Version 107 adds one nullable column; every snapshot already kept
// stays exactly as it was, with no figure invented for it.
@Tags(['db'])
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// What takes the current schema back to version 106 ([downgradesTo]).
const v107Downgrades = <String>[
  'ALTER TABLE fx_snapshots DROP COLUMN inverse_rate_micros',
];

const _rows =
    'SELECT id, from_currency, to_currency, rate_micros, on_day, source, '
    'entered_rate, entered_inverse FROM fx_snapshots ORDER BY id';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('fx_snapshot_inverse');
    file = File('${dir.path}/space.sqlite');
    // Made new, then taken back to version 106: no inverse column.
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final s = raw.sqlite3.open(file.path);
    s
      ..execute(
        'INSERT INTO fx_snapshots (from_currency, to_currency, rate_micros, '
        'on_day, source, entered_rate, entered_inverse, created_at) VALUES '
        "('EUR', 'KES', 147340504, 20261031, 'manual', '0.006787', 1, 100)",
      )
      ..execute(
        'INSERT INTO fx_snapshots (from_currency, to_currency, rate_micros, '
        'on_day, source, entered_inverse, created_at) VALUES '
        "('USD', 'KES', 129202500, 20261031, 'manual', 0, 100)",
      )
      ..execute(v107Downgrades.single)
      ..execute('PRAGMA user_version = 106')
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
        "SELECT name FROM pragma_table_info('fx_snapshots') "
        "WHERE name = 'inverse_rate_micros'",
      )
      .map((r) => r.values)
      .toList();

  test('version 107 adds the column and changes no row', () async {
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
      ['inverse_rate_micros'],
    ]);
    expect(s.select(_rows).map((r) => r.values).toList(), rows);
    // Nothing is parsed back from the typed text: snapshots kept before
    // 107 convert at their millionths, as before.
    expect(
      s
          .select('SELECT inverse_rate_micros FROM fx_snapshots')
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
      ..execute('PRAGMA user_version = 106')
      ..close();

    await open();

    final again = raw.sqlite3.open(file.path);
    addTearDown(again.close);
    expect(column(again), [
      ['inverse_rate_micros'],
    ]);
    expect(again.select(_rows).map((r) => r.values).toList(), rows);
  });
}
