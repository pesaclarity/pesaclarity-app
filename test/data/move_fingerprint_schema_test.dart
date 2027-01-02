// Version 117 (D-41): space_moves gains what the original and its copy held
// when it was written (fingerprint) and how the person settled a move that
// stopped (resolution). Moves recorded before it keep working, known by
// amount and time as before. Made-up data only.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

const v117Downgrades = <String>[
  'ALTER TABLE space_moves DROP COLUMN resolution',
  'ALTER TABLE space_moves DROP COLUMN fingerprint',
];

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('move_fingerprint_schema');
    file = File('${dir.path}/space.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final s = raw.sqlite3.open(file.path);
    for (final sql in v117Downgrades) {
      s.execute(sql);
    }
    s
      ..execute(
        'INSERT INTO space_moves (operation_id, kind, source_space_id, '
        'source_transaction_id, target_transaction_id, amount_minor, '
        'occurred_at, state, attempts, created_at, updated_at) VALUES '
        "('op1', 'switch_away', 'personal', 7, 3, 150000, 100, 'copied', 1, 100, 100), "
        "('op2', 'switch_away', 'personal', 8, 4, 2000, 200, 'failed', 5, 200, 200)",
      )
      ..execute('PRAGMA user_version = 116')
      ..dispose();
  });

  tearDown(() => dir.delete(recursive: true));

  List<Map<String, Object?>> rows() {
    final s = raw.sqlite3.open(file.path);
    final all = [
      for (final r in s.select(
        'SELECT operation_id, state, attempts, fingerprint, resolution '
        'FROM space_moves ORDER BY id',
      ))
        Map.of(r),
    ];
    s.dispose();
    return all;
  }

  Future<void> upgrade() async {
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
  }

  test('adds both columns, empty, and keeps every move as it was', () async {
    await upgrade();

    expect(rows(), [
      {
        'operation_id': 'op1',
        'state': 'copied',
        'attempts': 1,
        'fingerprint': null,
        'resolution': null,
      },
      {
        'operation_id': 'op2',
        'state': 'failed',
        'attempts': 5,
        'fingerprint': null,
        'resolution': null,
      },
    ]);
    final s = raw.sqlite3.open(file.path);
    expect(s.select('PRAGMA user_version').first.values.first, 117);
    s.dispose();
  });

  test('runs again without change', () async {
    await upgrade();
    final s = raw.sqlite3.open(file.path)
      ..execute('PRAGMA user_version = 116')
      ..dispose();
    await upgrade();

    expect(rows(), hasLength(2));
  });

  test('a resolution other than the two known is refused', () async {
    await upgrade();
    final s = raw.sqlite3.open(file.path);
    expect(
      () => s.execute(
        "UPDATE space_moves SET resolution = 'deleted' WHERE operation_id = "
        "'op2'",
      ),
      throwsA(isA<raw.SqliteException>()),
    );
    s.dispose();
  });
}
