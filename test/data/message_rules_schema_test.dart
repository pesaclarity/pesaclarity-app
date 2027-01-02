// Version 111 (Phase 1, S5 and S6; decision D-10): message rules, with the
// notice formats remembered so far copied in and the setting left as it
// was; review items gain their rule; and balance observations rebuilt to
// keep a balance enquiry's balance with no transaction. Every row is kept.
@Tags(['db'])
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/domain/reader/notice_format.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// What takes the current schema back to version 110 ([downgradesTo]).
final v111Downgrades = <String>[
  'ALTER TABLE review_items DROP COLUMN rule_id',
  'DROP TABLE IF EXISTS message_rules',
  'CREATE TABLE "balance_observations_v110" ("id" INTEGER NOT NULL '
      'PRIMARY KEY AUTOINCREMENT, "account_id" INTEGER NULL REFERENCES '
      'accounts (id), "debt_id" INTEGER NULL REFERENCES debts (id), "at" '
      'INTEGER NOT NULL, "balance_minor" INTEGER NOT NULL, "currency" TEXT '
      'NOT NULL, "kind" TEXT NOT NULL, "transaction_id" INTEGER NULL '
      'REFERENCES transactions (id), "import_id" INTEGER NULL REFERENCES '
      'imports (id), "recorded_at" INTEGER NOT NULL, CHECK ((account_id IS '
      "NULL) != (debt_id IS NULL)), CHECK (kind IN ('message', 'statement', "
      "'typed', 'lender', 'opening')), CHECK (kind <> 'message' OR "
      "transaction_id IS NOT NULL), CHECK (kind <> 'statement' OR import_id "
      'IS NOT NULL))',
  'INSERT INTO balance_observations_v110 SELECT id, account_id, debt_id, '
      'at, balance_minor, currency, kind, transaction_id, import_id, '
      "recorded_at FROM balance_observations WHERE kind <> 'enquiry'",
  // Triggers on transactions name the table: renamed the way drift's own
  // rebuild does, without checking them.
  'PRAGMA legacy_alter_table = ON',
  'DROP TABLE balance_observations',
  'ALTER TABLE balance_observations_v110 RENAME TO balance_observations',
  'PRAGMA legacy_alter_table = OFF',
  'CREATE INDEX balance_observations_account ON balance_observations '
      '(account_id, at)',
  'CREATE INDEX balance_observations_debt ON balance_observations '
      '(debt_id, at)',
];

const _observations =
    'SELECT id, account_id, debt_id, at, balance_minor, currency, kind, '
    'transaction_id, import_id, recorded_at FROM balance_observations '
    'ORDER BY id';
const _reviews =
    'SELECT id, institution_id, sender, received_at, message_hash, body, '
    'reason, resolved_at FROM review_items ORDER BY id';
const _setting =
    "SELECT value FROM app_settings WHERE key = 'review_notice_formats'";
const _rules =
    'SELECT institution_id, sender, account_id, kind, pattern, fingerprint, '
    'action, enabled, disabled_at, match_count FROM message_rules ORDER BY '
    'institution_id, fingerprint';
const _shape =
    'SELECT type, name, sql FROM sqlite_master WHERE tbl_name IN '
    "('balance_observations', 'review_items', 'message_rules') ORDER BY "
    'type, name';

/// A made-up offer, the same each time but for its short reference.
String _offer(int ref) =>
    'Enjoy double data this weekend. Dial *000#. Ref $ref';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('message_rules');
    file = File('${dir.path}/space.sqlite');
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final s = raw.sqlite3.open(file.path);
    for (final d in v111Downgrades) {
      s.execute(d);
    }
    // Synthetic: an account with a typed balance kept, a message waiting
    // to be checked, and two notice formats remembered for one bank.
    s
      ..execute(
        'INSERT INTO accounts (id, name, type, currency, '
        'opening_balance_minor, opening_date) VALUES (1, '
        "'Sample bank', 'bank', 'KES', 0, 1790000000)",
      )
      ..execute(
        'INSERT INTO balance_observations (account_id, at, balance_minor, '
        "currency, kind, recorded_at) VALUES (1, 1796000000, 500000, 'KES', "
        "'typed', 1796000100)",
      )
      ..execute(
        'INSERT INTO review_items (institution_id, sender, received_at, '
        "message_hash, body, reason) VALUES ('sample_bank', 'SAMPLEBANK', "
        "1796000000, 'hash-1', 'Your one-time code is 4821', 'unmatched')",
      )
      ..execute(
        'INSERT INTO review_items (institution_id, sender, received_at, '
        "message_hash, body, reason) VALUES ('sample_bank', 'SAMPLEBANK', "
        "1796000100, 'hash-offer', '${_offer(7)}', 'unmatched')",
      )
      ..execute(
        "INSERT INTO app_settings (key, value) VALUES ('review_notice_formats', "
        "'{\"sample_bank\": [\"${noticeFormat(_offer(1))}\", \"bbb\"]}')",
      )
      ..execute('PRAGMA user_version = 110')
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

  test('version 111 keeps every row and copies the formats in', () async {
    final before = raw.sqlite3.open(file.path);
    final observations = all(before, _observations);
    final reviews = all(before, _reviews);
    final setting = all(before, _setting);
    before.close();
    await open();
    final s = raw.sqlite3.open(file.path);
    addTearDown(s.close);
    expect(
      s.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(all(s, _observations), observations);
    expect(all(s, _reviews), reviews);
    expect(all(s, _setting), setting);
    // The offer waiting in the remembered format is set aside by its rule,
    // as it was by the format; the code is not.
    final offerRule = s
        .select('SELECT id FROM message_rules WHERE fingerprint = ?', [
          noticeFormat(_offer(1)),
        ])
        .single
        .values
        .single;
    expect(
      all(s, 'SELECT message_hash, rule_id FROM review_items ORDER BY id'),
      [
        ['hash-1', null],
        ['hash-offer', offerRule],
      ],
    );
    final formats = {
      for (final r in all(s, _rules)) r[5]: [...r.take(5), ...r.skip(6)],
    };
    expect(formats, {
      noticeFormat(_offer(1)): [
        'sample_bank',
        null,
        null,
        'other',
        null,
        'set_aside',
        1,
        null,
        1,
      ],
      'bbb': [
        'sample_bank',
        null,
        null,
        'other',
        null,
        'set_aside',
        1,
        null,
        0,
      ],
    });
    // An enquiry's balance can now be kept with no transaction, by its
    // message; never without one.
    s.execute(
      'INSERT INTO balance_observations (account_id, at, balance_minor, '
      'currency, kind, recorded_at, message_hash) VALUES (1, 1796100000, '
      "480000, 'KES', 'enquiry', 1796100000, 'hash-2')",
    );
    expect(
      () => s.execute(
        'INSERT INTO balance_observations (account_id, at, balance_minor, '
        "currency, kind, recorded_at) VALUES (1, 1796100000, 480000, 'KES', "
        "'enquiry', 1796100000)",
      ),
      throwsA(isA<raw.SqliteException>()),
    );
    expect(s.select('PRAGMA foreign_key_check'), isEmpty);
    expect(s.select('PRAGMA integrity_check').first.values.first, 'ok');
  });

  test('running the step again changes nothing (idempotent)', () async {
    await open();
    final first = raw.sqlite3.open(file.path);
    final shape = all(first, _shape);
    final rules = all(first, _rules);
    final observations = all(first, _observations);
    first
      ..execute('PRAGMA user_version = 110')
      ..close();
    await open();
    final again = raw.sqlite3.open(file.path);
    addTearDown(again.close);
    expect(all(again, _shape), shape);
    expect(all(again, _rules), rules);
    expect(all(again, _observations), observations);
  });

  test('a step that fails leaves version 110 with its rows', () async {
    final before = raw.sqlite3.open(file.path);
    final observations = all(before, _observations);
    final shape = all(before, _shape);
    // A view already has the new table's name: the step fails.
    before
      ..execute('CREATE VIEW message_rules AS SELECT 1 AS x')
      ..close();
    final failed = AppDatabase(NativeDatabase(file));
    await expectLater(failed.customSelect('SELECT 1').get(), throwsA(anything));
    await failed.close();
    final check = raw.sqlite3.open(file.path);
    expect(check.select('PRAGMA user_version').first.values.first, 110);
    expect(all(check, _observations), observations);
    check.execute('DROP VIEW message_rules');
    expect(all(check, _shape), shape);
    check.close();
    await open();
    final ok = raw.sqlite3.open(file.path);
    addTearDown(ok.close);
    expect(all(ok, _observations), observations);
    expect(
      ok.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
  });
}
