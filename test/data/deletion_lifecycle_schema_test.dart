// Version 110 (Phase 1, S4; decisions D-10, D-12): who deleted a
// transaction and from where, when it was put back, each edit's earlier
// values, and tombstones rebuilt so a purged one keeps only what stops
// reimport. Every row is kept.
@Tags(['db'])
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

const _evidenceColumns =
    'kind, key, transaction_id, pair_transaction_id, account_id, '
    'message_hash, twin_message_hash, dedupe_key, receipt_no, amount_minor, '
    'direction, transaction_kind, occurred_at, space_id, snapshot_json, '
    'recorded_at';

String _tombstoneValues(String r) =>
    "'tombstone', 'tombstone:' || $r.transaction_id, $r.transaction_id, "
    'NULL, $r.account_id, $r.message_hash, $r.twin_message_hash, NULL, '
    '$r.receipt_no, $r.amount_minor, $r.direction, $r.kind, $r.occurred_at, '
    'NULL, NULL, $r.deleted_at';

/// What takes the current schema back to version 109 ([downgradesTo]).
final v110Downgrades = <String>[
  'DROP TABLE IF EXISTS transaction_versions',
  'ALTER TABLE deleted_transactions DROP COLUMN restored_at',
  'ALTER TABLE deleted_transactions DROP COLUMN source',
  'ALTER TABLE deleted_transactions DROP COLUMN deleted_by',
  'CREATE TABLE "tombstones_v109" ("transaction_id" INTEGER NOT NULL, '
      '"account_id" INTEGER NOT NULL, "message_hash" TEXT NULL, '
      '"twin_message_hash" TEXT NULL, "receipt_no" TEXT NULL, '
      '"amount_minor" INTEGER NOT NULL, "direction" TEXT NOT NULL, '
      '"kind" TEXT NULL, "occurred_at" INTEGER NOT NULL, "deleted_at" '
      'INTEGER NOT NULL, PRIMARY KEY ("transaction_id"))',
  'INSERT INTO tombstones_v109 SELECT transaction_id, account_id, '
      'message_hash, twin_message_hash, receipt_no, amount_minor, direction, '
      'kind, occurred_at, deleted_at FROM tombstones',
  'DROP TABLE tombstones',
  'ALTER TABLE tombstones_v109 RENAME TO tombstones',
  'CREATE INDEX tombstones_message ON tombstones (message_hash)',
  'CREATE INDEX tombstones_receipt ON tombstones (account_id, receipt_no)',
  'CREATE INDEX tombstones_twin ON tombstones (twin_message_hash)',
  'CREATE TRIGGER tombstones_evidence_insert AFTER INSERT ON tombstones '
      'BEGIN INSERT OR REPLACE INTO evidence ($_evidenceColumns) VALUES '
      '(${_tombstoneValues('NEW')}); END',
  'CREATE TRIGGER tombstones_evidence_update AFTER UPDATE ON tombstones '
      "BEGIN DELETE FROM evidence WHERE key = 'tombstone:' || "
      'OLD.transaction_id; INSERT OR REPLACE INTO evidence '
      "($_evidenceColumns) VALUES (${_tombstoneValues('NEW')}); END",
  'CREATE TRIGGER tombstones_evidence_delete AFTER DELETE ON tombstones '
      "BEGIN DELETE FROM evidence WHERE key = 'tombstone:' || "
      'OLD.transaction_id; END',
];

const _tombstones =
    'SELECT transaction_id, account_id, message_hash, twin_message_hash, '
    'receipt_no, amount_minor, direction, kind, occurred_at, deleted_at '
    'FROM tombstones ORDER BY transaction_id';
const _deleted =
    'SELECT transaction_id, occurred_at, deleted_at, snapshot FROM '
    'deleted_transactions ORDER BY transaction_id';
const _evidence =
    "SELECT $_evidenceColumns FROM evidence WHERE kind IN ('tombstone', "
    "'deleted') ORDER BY key";
const _shape =
    'SELECT type, name, sql FROM sqlite_master WHERE tbl_name IN '
    "('tombstones', 'deleted_transactions', 'transaction_versions') "
    'ORDER BY type, name';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('deletion_lifecycle');
    file = File('${dir.path}/space.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final s = raw.sqlite3.open(file.path);
    for (final d in v110Downgrades) {
      s.execute(d);
    }
    // Synthetic: an SMS payment deleted on 2 Dec, kept in Recently deleted
    // with its tombstone.
    s
      ..execute(
        'INSERT INTO tombstones (transaction_id, account_id, message_hash, '
        'receipt_no, amount_minor, direction, kind, occurred_at, '
        "deleted_at) VALUES (41, 1, 'hash-41', 'TLB1ABC2DE', 250000, "
        "'outflow', 'paybill', 1796000000, 1796100000)",
      )
      ..execute(
        'INSERT INTO deleted_transactions (transaction_id, occurred_at, '
        "deleted_at, snapshot) VALUES (41, 1796000000, 1796100000, '{}')",
      )
      ..execute('PRAGMA user_version = 109')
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

  test('version 110 keeps every row and evidence in step', () async {
    final before = raw.sqlite3.open(file.path);
    final tombstones = all(before, _tombstones);
    final deleted = all(before, _deleted);
    final evidence = all(before, _evidence);
    before.close();
    await open();
    final s = raw.sqlite3.open(file.path);
    addTearDown(s.close);
    expect(
      s.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(all(s, _tombstones), tombstones);
    expect(all(s, _deleted), deleted);
    expect(all(s, _evidence), evidence);
    expect(
      s
          .select(
            'SELECT deleted_by, source, restored_at FROM deleted_transactions',
          )
          .single
          .values,
      [null, null, null],
    );
    // A tombstone can now be cut down, and evidence follows it.
    s.execute(
      'UPDATE tombstones SET amount_minor = NULL, direction = NULL, '
      'purged_at = 1798700000 WHERE transaction_id = 41',
    );
    expect(
      s
          .select(
            'SELECT amount_minor, direction FROM evidence WHERE key = '
            "'tombstone:41'",
          )
          .single
          .values,
      [null, null],
    );
    expect(s.select('SELECT * FROM transaction_versions'), isEmpty);
    expect(s.select('PRAGMA foreign_key_check'), isEmpty);
    expect(s.select('PRAGMA integrity_check').first.values.first, 'ok');
  });

  test('running the step again changes nothing (idempotent)', () async {
    await open();
    final first = raw.sqlite3.open(file.path);
    final shape = all(first, _shape);
    final tombstones = all(first, _tombstones);
    first
      ..execute('PRAGMA user_version = 109')
      ..close();
    await open();
    final again = raw.sqlite3.open(file.path);
    addTearDown(again.close);
    expect(all(again, _shape), shape);
    expect(all(again, _tombstones), tombstones);
  });

  test('a step that fails leaves version 109 with its rows', () async {
    final before = raw.sqlite3.open(file.path);
    final tombstones = all(before, _tombstones);
    final shape = all(before, _shape);
    // A view already has the new table's name: the step fails.
    before
      ..execute('CREATE VIEW transaction_versions AS SELECT 1 AS x')
      ..close();
    final failed = AppDatabase(NativeDatabase(file));
    await expectLater(failed.customSelect('SELECT 1').get(), throwsA(anything));
    await failed.close();
    final check = raw.sqlite3.open(file.path);
    expect(check.select('PRAGMA user_version').first.values.first, 109);
    expect(all(check, _tombstones), tombstones);
    check.execute('DROP VIEW transaction_versions');
    expect(all(check, _shape), shape);
    check.close();
    await open();
    final ok = raw.sqlite3.open(file.path);
    addTearDown(ok.close);
    expect(all(ok, _tombstones), tombstones);
    expect(
      ok.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
  });
}
