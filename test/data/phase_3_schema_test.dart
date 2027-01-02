// Version 113 (Phase 3, D-22): account_owners and account_rate_history
// created, the history given one row per rate kept before, as of when it
// was set; transactions gain route_source (null on every row) and
// balance_observations measure (`balance` on every row).
@Tags(['db'])
library;

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

/// What takes the current schema back to version 112 ([downgradesTo]).
const v113Downgrades = <String>[
  'DROP TABLE IF EXISTS account_owners',
  'DROP TABLE IF EXISTS account_rate_history',
  'ALTER TABLE transactions DROP COLUMN route_source',
  'ALTER TABLE balance_observations DROP COLUMN measure',
];

const _transactions =
    'SELECT id, account_id, occurred_at, amount_minor, direction, fee_minor, '
    'currency, source FROM transactions ORDER BY id';
const _observations =
    'SELECT id, account_id, at, balance_minor, currency, kind, '
    'message_hash FROM balance_observations ORDER BY id';
const _rates =
    'SELECT account_id, rate_basis_points, rate_set_at, start_day, '
    'term_months, paid_monthly FROM account_rates ORDER BY account_id';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('phase_3_schema');
    file = File('${dir.path}/space.sqlite');
    // Made new, then taken back to version 112 with rows that version 113
    // touches.
    final db = AppDatabase(NativeDatabase(file));
    await db.customSelect('SELECT 1').get();
    await db.close();
    final s = raw.sqlite3.open(file.path)..execute('PRAGMA foreign_keys = OFF');
    for (final sql in v113Downgrades) {
      s.execute(sql);
    }
    s
      ..execute(
        'INSERT INTO accounts (name, type, institution_id, currency, '
        "opening_balance_minor, opening_date) VALUES ('M-Pesa', "
        "'mobileMoney', 'mpesa', 'KES', 0, 100), ('Money market', "
        "'moneyMarket', 'etica', 'KES', 0, 100), ('Fixed deposit', 'bank', "
        "'kcb', 'KES', 0, 100)",
      )
      ..execute(
        'INSERT INTO transactions (account_id, occurred_at, amount_minor, '
        'direction, fee_minor, currency, source) VALUES (1, 200, 40000, '
        "'outflow', 0, 'KES', 'manual')",
      )
      ..execute(
        'INSERT INTO balance_observations (account_id, at, balance_minor, '
        'currency, kind, recorded_at, message_hash) VALUES (1, 300, 95000, '
        "'KES', 'enquiry', 300, 'h1'), (1, 400, 90000, 'KES', 'typed', 400, "
        'NULL)',
      )
      ..execute(
        'INSERT INTO account_rates (account_id, rate_basis_points, '
        'rate_set_at, start_day, term_months, paid_monthly) VALUES '
        '(2, 1120, 500, NULL, NULL, NULL), (3, 1300, 600, 20261101, 12, 1)',
      )
      ..execute('PRAGMA user_version = 112')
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

  test('version 113 adds the tables and columns and keeps every row', () async {
    final before = raw.sqlite3.open(file.path);
    final transactions = all(before, _transactions);
    final observations = all(before, _observations);
    final rates = all(before, _rates);
    before.close();
    expect((transactions.length, observations.length, rates.length), (1, 2, 2));

    await open();

    final s = raw.sqlite3.open(file.path);
    addTearDown(s.close);
    expect(
      s.select('PRAGMA user_version').first.values.first,
      AppDatabase.latestSchemaVersion,
    );
    expect(all(s, _transactions), transactions);
    expect(all(s, _observations), observations);
    expect(
      all(s, _rates),
      rates,
      reason: 'the kept rates are left as they are',
    );
    // No row from before says why it is in its space.
    expect(all(s, 'SELECT route_source FROM transactions'), [
      [null],
    ]);
    // Every figure kept before is a balance.
    expect(all(s, 'SELECT measure FROM balance_observations'), [
      ['balance'],
      ['balance'],
    ]);
    // One history row per rate, from when it was set.
    expect(
      all(
        s,
        'SELECT account_id, rate_basis_points, effective_from, '
        'interest_kind, compounding, source, recorded_at FROM '
        'account_rate_history ORDER BY account_id',
      ),
      [
        [2, 1120, 500, null, null, 'existing', 500],
        [3, 1300, 600, null, null, 'existing', 600],
      ],
    );
    // Nobody's accounts are assigned by the upgrade: Personal does that
    // with the other spaces' accounts in view (D-24).
    expect(all(s, 'SELECT COUNT(*) FROM account_owners'), [
      [0],
    ]);
  });

  test('version 113 runs again safely and copies each rate once', () async {
    await open();
    raw.sqlite3.open(file.path)
      ..execute('PRAGMA user_version = 112')
      ..close();
    await open();
    final s = raw.sqlite3.open(file.path);
    addTearDown(s.close);
    expect(all(s, 'SELECT COUNT(*) FROM account_rate_history'), [
      [2],
    ]);
  });

  test(
    'the new columns and tables refuse values outside their lists',
    () async {
      await open();
      final s = raw.sqlite3.open(file.path);
      addTearDown(s.close);
      void refused(String sql) => expect(
        () => s.execute(sql),
        throwsA(isA<raw.SqliteException>()),
        reason: sql,
      );
      refused("UPDATE transactions SET route_source = 'guess'");
      refused("UPDATE balance_observations SET measure = 'limit'");
      refused(
        'INSERT INTO account_rate_history (account_id, rate_basis_points, '
        "effective_from, source, recorded_at) VALUES (2, 1, 700, 'guess', 700)",
      );
      refused(
        'INSERT INTO account_rate_history (account_id, rate_basis_points, '
        "effective_from, source, recorded_at) VALUES (2, 1120, 500, 'user', "
        '700)',
      );
      refused(
        'INSERT INTO account_owners (identity_kind, identity_value, state, '
        "space_id, source, created_at) VALUES ('line', '0700', 'exclusive', "
        "NULL, 'inferred', 1)",
      );
      refused(
        'INSERT INTO account_owners (identity_kind, identity_value, state, '
        "space_id, source, created_at) VALUES ('line', '0700', 'unassigned', "
        "'biz', 'inferred', 1)",
      );
      refused(
        'INSERT INTO account_owners (identity_kind, identity_value, state, '
        "space_id, source, created_at) VALUES ('line', '0700', 'exclusive', "
        "'biz', 'user', 1)",
      );
      s.execute(
        'INSERT INTO account_owners (identity_kind, identity_value, state, '
        "space_id, source, created_at) VALUES ('till', '600000', 'exclusive', "
        "'biz', 'existing', 1)",
      );
      refused(
        'INSERT INTO account_owners (identity_kind, identity_value, state, '
        "space_id, source, created_at) VALUES ('till', '600000', 'shared', "
        "'biz', 'existing', 1)",
      );
    },
  );
}
