// Version 101: a savings rise nobody explained is not interest until the
// person says so (E1, E2, DB-25); a hand loan repayment names the
// transaction that carried it (DB-1, DB-2); more rules the money tables
// keep themselves (DB-10, DB-36); four empty tables for later
// consolidation (doc 20 §5); and calendar colours. On upgrade no stored
// value changes meaning: every savings reading keeps its answer exactly as
// stored; a hand record is linked only where one transaction, and only
// one, is the same payment (the same loan, amount and local day); rows
// that already break a rule stay as they are and are listed, and only a
// new write that would break one is refused. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/integrity_triggers.dart';
import 'package:sqlite3/sqlite3.dart' hide Row;

import '../domain/fixtures.dart';

/// Takes a current file back to version 100.
final v101Downgrades = [
  // Version 103's triggers read the columns and tables dropped below.
  for (final trigger in [
    ...version103Triggers,
    ...evidenceTriggers,
    ...checkpointTriggers,
  ])
    'DROP TRIGGER IF EXISTS $trigger',
  for (final trigger in version101Triggers) 'DROP TRIGGER IF EXISTS $trigger',
  for (final index in version101Indexes) 'DROP INDEX IF EXISTS $index',
  'DROP TABLE IF EXISTS reconciliation_items',
  'DROP TABLE IF EXISTS balance_observations',
  'DROP TABLE IF EXISTS pending_settlements',
  'DROP TABLE IF EXISTS money_allocations',
  'ALTER TABLE loan_payments DROP COLUMN transaction_id',
  'ALTER TABLE recurring DROP COLUMN colour',
  'ALTER TABLE hour_entries DROP COLUMN colour',
  'ALTER TABLE quick_records DROP COLUMN lent_loan_id',
  // gap_is_interest as version 100 kept it: never null, true by default.
  'CREATE TABLE savings_readings_v100 ("id" INTEGER NOT NULL PRIMARY KEY '
      'AUTOINCREMENT, "pocket_id" INTEGER NOT NULL REFERENCES '
      'savings_pockets (id) ON DELETE CASCADE, "at" INTEGER NOT NULL, '
      '"balance_minor" INTEGER NOT NULL, "gap_is_interest" INTEGER NOT NULL '
      'DEFAULT 1 CHECK ("gap_is_interest" IN (0, 1)), "from_message" INTEGER '
      'NOT NULL DEFAULT 0 CHECK ("from_message" IN (0, 1)))',
  'INSERT INTO savings_readings_v100 SELECT id, pocket_id, at, balance_minor, '
      'COALESCE(gap_is_interest, 1), from_message FROM savings_readings',
  'DROP TABLE savings_readings',
  'ALTER TABLE savings_readings_v100 RENAME TO savings_readings',
  'CREATE UNIQUE INDEX savings_readings_pocket ON savings_readings '
      '(pocket_id, at)',
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v101'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<List<Map<String, Object?>>> all(
    AppDatabase db,
    String table,
  ) async => [
    for (final r
        in await db.customSelect('SELECT * FROM $table ORDER BY rowid').get())
      r.data,
  ];

  Future<Map<String, Object?>> column(
    AppDatabase db,
    String table,
    String name,
  ) async =>
      (await db
              .customSelect(
                "SELECT * FROM pragma_table_info('$table') WHERE name = ?",
                variables: [Variable(name)],
              )
              .getSingle())
          .data;

  /// Seconds since the epoch, as the database keeps times.
  int s(DateTime at) => at.millisecondsSinceEpoch ~/ 1000;

  /// A version-100 file: hand repayments with and without one matching
  /// transaction, savings readings answered both ways, and rows that break
  /// each new rule, written before the rules existed.
  Future<
    ({
      int sameDay,
      int sameDayTxn,
      int lentHand,
      int lentTxn,
      int interestHand,
      int interestTxn,
      List<int> ambiguous,
      int midnight,
      List<int> readings,
      List<int> paymentReversals,
      List<int> creditReversals,
      List<int> halfPair,
      List<Map<String, Object?>> readingsBefore,
      List<Map<String, Object?>> handBefore,
    })
  >
  version100(File file) async {
    final db = AppDatabase(NativeDatabase(file));
    for (final st in v101Downgrades) {
      await db.customStatement(st);
    }
    Future<int> insert(String sql, List<Object?> args) async {
      await db.customStatement(sql, args);
      return (await db
              .customSelect('SELECT last_insert_rowid() AS id')
              .getSingle())
          .read<int>('id');
    }

    final bank = await insert(
      "INSERT INTO accounts (name, type, opening_date) VALUES ('EXAMPLE "
      "Bank', 'bank', ?)",
      [s(DateTime.utc(2026))],
    );
    Future<int> debt(String lender) => insert(
      'INSERT INTO debts (lender, type, starting_balance_minor, is_formal) '
      "VALUES (?, 'family', ?, 0)",
      [lender, kes(100000)],
    );
    Future<int> txn(
      DateTime at,
      int amount, {
      int? debtId,
      int? lentLoanId,
      required bool out,
    }) => insert(
      'INSERT INTO transactions (account_id, occurred_at, amount_minor, '
      "direction, source, debt_id, lent_loan_id) VALUES (?, ?, ?, ?, 'sms', "
      '?, ?)',
      [bank, s(at), amount, out ? 'outflow' : 'inflow', debtId, lentLoanId],
    );
    Future<int> hand(
      DateTime at,
      int amount, {
      int? debtId,
      int? lentLoanId,
      int? interest,
    }) => insert(
      'INSERT INTO loan_payments (debt_id, lent_loan_id, paid_on, '
      'amount_minor, interest_part_minor) VALUES (?, ?, ?, ?, ?)',
      [debtId, lentLoanId, s(at), amount, interest],
    );

    // One hand record and its message the same day: linked.
    final d1 = await debt('EXAMPLE Aunt');
    final sameDay = await hand(
      DateTime(2026, 11, 10, 9),
      kes(10000),
      debtId: d1,
    );
    final sameDayTxn = await txn(
      DateTime(2026, 11, 10, 18),
      kes(10000),
      debtId: d1,
      out: true,
    );
    // Money lent: 4,000 by hand and the same 4,000 in: linked.
    final loan = await insert(
      'INSERT INTO lent_loans (person, amount_minor, currency, lent_on) '
      "VALUES ('EXAMPLE Friend', ?, 'KES', ?)",
      [kes(10000), s(DateTime(2026, 11, 1, 12))],
    );
    final lentHand = await hand(
      DateTime(2026, 11, 5, 8),
      kes(4000),
      lentLoanId: loan,
    );
    final lentTxn = await txn(
      DateTime(2026, 11, 5, 20),
      kes(4000),
      lentLoanId: loan,
      out: false,
    );
    // The interest typed by hand, none on the message: it moves.
    final d2 = await debt('EXAMPLE Uncle');
    final interestHand = await hand(
      DateTime(2026, 11, 12, 9),
      kes(10000),
      debtId: d2,
      interest: kes(2000),
    );
    final interestTxn = await txn(
      DateTime(2026, 11, 12, 10),
      kes(10000),
      debtId: d2,
      out: true,
    );
    // Two hand records and one message: which is it? Not linked.
    final d3 = await debt('EXAMPLE Cousin');
    final ambiguous = [
      await hand(DateTime(2026, 11, 15, 9), kes(5000), debtId: d3),
      await hand(DateTime(2026, 11, 15, 11), kes(5000), debtId: d3),
    ];
    await txn(DateTime(2026, 11, 15, 12), kes(5000), debtId: d3, out: true);
    // Either side of midnight: not the same day, not linked.
    final midnight = await hand(
      DateTime(2026, 11, 20, 23, 30),
      kes(3000),
      debtId: d3,
    );
    await txn(DateTime(2026, 11, 21, 0, 30), kes(3000), debtId: d3, out: true);

    // Savings readings answered both ways, as version 100 stored them.
    final saver = await insert(
      'INSERT INTO accounts (name, type, opening_date, product) VALUES '
      "('EXAMPLE Saver', 'savings', ?, 'chumz')",
      [s(DateTime.utc(2026))],
    );
    final pocket = await insert(
      'INSERT INTO savings_pockets (account_id, code, name) VALUES (?, '
      "'', 'EXAMPLE goal')",
      [saver],
    );
    final readings = [
      for (final (day, yes) in [(1, 1), (10, 0), (20, 1)])
        await insert(
          'INSERT INTO savings_readings (pocket_id, at, balance_minor, '
          'gap_is_interest) VALUES (?, ?, ?, ?)',
          [pocket, s(DateTime.utc(2026, 11, day)), kes(1000 + day), yes],
        ),
    ];

    // Two live reversals of one invoice payment, of one client credit,
    // and a half-written transfer pair: an older app could leave these.
    final client = await insert(
      "INSERT INTO clients (name, created_at) VALUES ('EXAMPLE Client', 0)",
      [],
    );
    final invoice = await insert(
      'INSERT INTO invoices (number, client, issued_on, bill_by, '
      'hours_detail, withholding, fees_minor, fees_shown_minor, created_at) '
      "VALUES ('INV-EX-1', 'EXAMPLE Client', 0, 'hours', 'day', 'none', "
      '100000, 100000, 0)',
      [],
    );
    Future<int> payment(int? reverses) => insert(
      'INSERT INTO invoice_payments (invoice_id, paid_on, applied_minor, '
      'invoiced_minor, arrived_minor, received_minor, received_currency, '
      'bank_rate_micros, reference_rate_micros, created_at, reverses_id) '
      "VALUES (?, 0, 1000, 1000, 1000, 1000, 'KES', 1000000, 1000000, 0, ?)",
      [invoice, reverses],
    );
    final paid = await payment(null);
    final paymentReversals = [await payment(paid), await payment(paid)];
    Future<int> credit(int amount, int? reverses) => insert(
      'INSERT INTO client_credits (client_id, currency, amount_minor, kind, '
      "on_day, reverses_id, created_at) VALUES (?, 'KES', ?, 'overpayment', "
      '20261101, ?, 0)',
      [client, amount, reverses],
    );
    final credited = await credit(500, null);
    final creditReversals = [
      await credit(-500, credited),
      await credit(-500, credited),
    ];
    final a = await txn(DateTime(2026, 11, 25, 9), kes(700), out: true);
    final b = await txn(DateTime(2026, 11, 25, 9), kes(700), out: false);
    await db.customStatement(
      'UPDATE transactions SET transfer_pair_id = ? WHERE id = ?',
      [b, a],
    );

    final readingsBefore = await all(db, 'savings_readings');
    final handBefore = await all(db, 'loan_payments');
    await db.customStatement('PRAGMA user_version = 100');
    await db.close();
    return (
      sameDay: sameDay,
      sameDayTxn: sameDayTxn,
      lentHand: lentHand,
      lentTxn: lentTxn,
      interestHand: interestHand,
      interestTxn: interestTxn,
      ambiguous: ambiguous,
      midnight: midnight,
      readings: readings,
      paymentReversals: paymentReversals,
      creditReversals: creditReversals,
      halfPair: [a],
      readingsBefore: readingsBefore,
      handBefore: handBefore,
    );
  }

  test('a version-100 file keeps every savings answer exactly as stored; '
      'new readings may stay unanswered', () async {
    final file = File('${dir.path}/savings.sqlite');
    final f = await version100(file);
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.data.values.single, AppDatabase.latestSchemaVersion);
    expect(await all(db, 'savings_readings'), f.readingsBefore);
    expect(
      [for (final r in await all(db, 'savings_readings')) r['gap_is_interest']],
      [1, 0, 1],
    );
    final gap = await column(db, 'savings_readings', 'gap_is_interest');
    expect(gap['notnull'], 0);
    expect(gap['dflt_value'], isNull);
    // A new reading stores null: nobody has said.
    await db.customStatement(
      'INSERT INTO savings_readings (pocket_id, at, balance_minor) SELECT '
      'pocket_id, at + 86400, balance_minor FROM savings_readings WHERE '
      'id = ?',
      [f.readings.last],
    );
    final added = await db
        .customSelect(
          'SELECT gap_is_interest FROM savings_readings ORDER BY id DESC '
          'LIMIT 1',
        )
        .getSingle();
    expect(added.data['gap_is_interest'], isNull);
    // The unique index came back.
    await expectLater(
      db.customStatement(
        'INSERT INTO savings_readings (pocket_id, at, balance_minor) SELECT '
        'pocket_id, at, 1 FROM savings_readings WHERE id = ?',
        [f.readings.first],
      ),
      throwsA(anything),
    );
  });

  test('a hand repayment is linked only to the one transaction that is the '
      'same payment', () async {
    final file = File('${dir.path}/links.sqlite');
    final f = await version100(file);
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    final linked = {
      for (final r in await all(db, 'loan_payments'))
        r['id']! as int: r['transaction_id'] as int?,
    };
    expect(linked[f.sameDay], f.sameDayTxn);
    expect(linked[f.lentHand], f.lentTxn);
    expect(linked[f.interestHand], f.interestTxn);
    expect(linked[f.ambiguous.first], isNull);
    expect(linked[f.ambiguous.last], isNull);
    expect(linked[f.midnight], isNull);
    // Nothing else on the hand records changed.
    expect([
      for (final r in await all(db, 'loan_payments'))
        {...r}..remove('transaction_id'),
    ], f.handBefore);
    // The 2,000 of interest typed by hand is now the message's, once.
    final interest = await db
        .customSelect(
          'SELECT interest_part_minor AS i FROM transactions WHERE id = ?',
          variables: [Variable(f.interestTxn)],
        )
        .getSingle();
    expect(interest.data['i'], kes(2000));
    final noInterest = await db
        .customSelect(
          'SELECT interest_part_minor AS i FROM transactions WHERE id = ?',
          variables: [Variable(f.sameDayTxn)],
        )
        .getSingle();
    expect(noInterest.data['i'], isNull);
  });

  test('rows that already break a rule stay and are listed; only a new '
      'write that breaks one is refused', () async {
    final file = File('${dir.path}/rules.sqlite');
    final f = await version100(file);
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    Future<void> refused(String sql, [List<Object?> args = const []]) =>
        expectLater(db.customStatement(sql, args), throwsA(anything));

    final found = await integrityViolations(db);
    expect(found['invoice_payments_one_live_reversal'], f.paymentReversals);
    expect(found['client_credits_one_live_reversal'], f.creditReversals);
    expect(found['transactions_pair_symmetric'], f.halfPair);
    expect(found.containsKey('loan_payments_transaction_on_loan'), isFalse);
    expect(found.containsKey('loan_payments_one_per_transaction'), isFalse);

    // A third reversal, of the payment or the credit, is refused.
    final paid =
        (await db
                .customSelect(
                  'SELECT reverses_id FROM invoice_payments WHERE id = ?',
                  variables: [Variable(f.paymentReversals.first)],
                )
                .getSingle())
            .read<int>('reverses_id');
    await refused(
      'INSERT INTO invoice_payments (invoice_id, paid_on, applied_minor, '
      'invoiced_minor, arrived_minor, received_minor, received_currency, '
      'bank_rate_micros, reference_rate_micros, created_at, reverses_id) '
      "SELECT invoice_id, 0, 1, 1, 1, 1, 'KES', 1, 1, 0, ? FROM "
      'invoice_payments WHERE id = ?',
      [paid, paid],
    );
    // Editing something else on such a row still works.
    await db.customStatement(
      "UPDATE invoice_payments SET reason = 'EXAMPLE' WHERE id = ?",
      [f.paymentReversals.last],
    );
    await db.customStatement(
      "UPDATE client_credits SET reason = 'EXAMPLE' WHERE id = ?",
      [f.creditReversals.last],
    );

    // A journal entry is never edited, except for its account.
    await db.customStatement(
      'INSERT INTO journal_entries (occurred_at, source_kind, source_id, '
      "memo, recorded_at) VALUES (0, 'transaction', ?, 'EXAMPLE', 0)",
      [f.sameDayTxn],
    );
    final entry =
        (await db
                .customSelect('SELECT MAX(id) AS id FROM journal_entries')
                .getSingle())
            .read<int>('id');
    for (final change in [
      "memo = 'changed'",
      'occurred_at = 1',
      'source_id = 999',
      "source_kind = 'opening'",
      'recorded_at = 5',
      "reason = 'EXAMPLE'",
    ]) {
      await refused('UPDATE journal_entries SET $change WHERE id = ?', [entry]);
    }
    await db.customStatement(
      'UPDATE journal_entries SET account_id = 1 WHERE id = ?',
      [entry],
    );
    await db.customStatement(
      "UPDATE journal_entries SET memo = 'EXAMPLE' WHERE id = ?",
      [entry],
    );

    // A transfer pairs two transactions with each other: the half pair is
    // finished, never pointed elsewhere, and nothing pairs with itself.
    final half = f.halfPair.single;
    final other =
        (await db
                .customSelect(
                  'SELECT transfer_pair_id AS p FROM transactions WHERE id = ?',
                  variables: [Variable(half)],
                )
                .getSingle())
            .read<int>('p');
    await refused(
      'UPDATE transactions SET transfer_pair_id = id WHERE id = ?',
      [f.sameDayTxn],
    );
    await db.customStatement(
      'UPDATE transactions SET transfer_pair_id = ? WHERE id = ?',
      [half, other],
    );
    expect(
      (await integrityViolations(db))
          .containsKey('transactions_pair_symmetric'),
      isFalse,
    );
    await refused('UPDATE transactions SET transfer_pair_id = ? WHERE id = ?', [
      other,
      f.sameDayTxn,
    ]);
    // A new row may not name a partner already paired elsewhere, nor
    // itself; a row copied in before its partner (a restore) may name one
    // still to come, which then points back.
    const copy =
        'INSERT INTO transactions (id, account_id, occurred_at, amount_minor, '
        'direction, source, transfer_pair_id) SELECT ?, account_id, '
        "occurred_at, 100, 'outflow', 'manual', ? FROM transactions "
        'WHERE id = ?';
    await refused(copy, [90001, other, f.sameDayTxn]);
    await refused(copy, [90001, 90001, f.sameDayTxn]);
    // (A copy runs with foreign keys off, as a restore does.)
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customStatement(copy, [90001, 90002, f.sameDayTxn]);
    await refused(copy, [90003, 90001, f.sameDayTxn]);
    await db.customStatement(copy, [90002, 90001, f.sameDayTxn]);
    await db.customStatement('PRAGMA foreign_keys = ON');
    expect(
      (await integrityViolations(db))
          .containsKey('transactions_pair_symmetric'),
      isFalse,
    );

    // A hand record links to a payment on its own loan, one record per
    // payment.
    await refused('UPDATE loan_payments SET transaction_id = ? WHERE id = ?', [
      f.lentTxn,
      f.midnight,
    ]);
    await refused('UPDATE loan_payments SET transaction_id = ? WHERE id = ?', [
      f.sameDayTxn,
      f.ambiguous.first,
    ]);
    await refused(
      'UPDATE loan_payments SET transaction_id = 99999 WHERE id = ?',
      [f.midnight],
    );
  });

  test('a link follows its transaction: unlinked when it goes or leaves the '
      'loan', () async {
    final file = File('${dir.path}/follow.sqlite');
    final f = await version100(file);
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    Future<int?> link(int id) async =>
        (await db
                    .customSelect(
                      'SELECT transaction_id AS t FROM loan_payments WHERE id = ?',
                      variables: [Variable(id)],
                    )
                    .getSingle())
                .data['t']
            as int?;

    await db.customStatement(
      'UPDATE transactions SET debt_id = NULL WHERE id = ?',
      [f.sameDayTxn],
    );
    expect(await link(f.sameDay), isNull);
    // Back on the loan: linked again by the same-day rule.
    await db.customStatement(
      'UPDATE transactions SET debt_id = (SELECT debt_id FROM loan_payments '
      'WHERE id = ?) WHERE id = ?',
      [f.sameDay, f.sameDayTxn],
    );
    expect(await link(f.sameDay), f.sameDayTxn);
    await db.customStatement('DELETE FROM transactions WHERE id = ?', [
      f.lentTxn,
    ]);
    expect(await link(f.lentHand), isNull);
  });

  test('a Got paid can name the one loan it relieves (DB-33): empty for '
      'every record kept, a loan that exists, let go when it goes', () async {
    final file = File('${dir.path}/quick.sqlite');
    await version100(file);
    final old = sqlite3.open(file.path);
    old.execute(
      'INSERT INTO quick_records (kind, at, amount_minor, method, party) '
      "VALUES ('gotPaid', 1793862000, 50000, 'cash', 'EXAMPLE customer')",
    );
    old.close();
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    Future<void> refused(String sql, [List<Object?> args = const []]) =>
        expectLater(db.customStatement(sql, args), throwsA(anything));

    final kept = await db.select(db.quickRecords).getSingle();
    expect(kept.lentLoanId, isNull);
    expect(kept.amountMinor, 50000);
    expect(
      (await integrityViolations(db))
          .containsKey('quick_records_lent_loan_exists'),
      isFalse,
    );

    final loan = await db
        .into(db.lentLoans)
        .insert(
          LentLoansCompanion.insert(
            person: 'EXAMPLE customer',
            amountMinor: 120000,
            lentOn: DateTime.utc(2026, 11, 2),
          ),
        );
    await refused('UPDATE quick_records SET lent_loan_id = 99999');
    await refused(
      'INSERT INTO quick_records (kind, at, amount_minor, method, '
      "lent_loan_id) VALUES ('gotPaid', 1793862000, 100, 'cash', 99999)",
    );
    await db.customStatement('UPDATE quick_records SET lent_loan_id = ?', [
      loan,
    ]);
    expect((await db.select(db.quickRecords).getSingle()).lentLoanId, loan);
    await db.customStatement('DELETE FROM lent_loans WHERE id = ?', [loan]);
    final after = await db.select(db.quickRecords).getSingle();
    expect(after.lentLoanId, isNull);
    expect(after.amountMinor, 50000);
  });

  test('the new tables start empty and keep their own rules', () async {
    final file = File('${dir.path}/tables.sqlite');
    final f = await version100(file);
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    Future<void> refused(String sql, [List<Object?> args = const []]) =>
        expectLater(db.customStatement(sql, args), throwsA(anything));

    for (final t in ['pending_settlements', 'balance_observations']) {
      expect(await all(db, t), isEmpty, reason: t);
    }
    // Owner decision (23 Dec 2026, D2 with Phase D): version 103 allocates
    // each hand repayment (DB-1): one linked to its transaction claims it
    // there; nothing else is in money_allocations. The 10,000 out is the
    // same-day hand repayment's, whole; it is let go here so the rules
    // below are tried on a transaction nothing claims.
    final handAllocations = await all(db, 'money_allocations');
    expect(
      {for (final r in handAllocations) r['target_kind']},
      {'loan_payment'},
    );
    expect(
      handAllocations
          .where((r) => r['transaction_id'] == f.sameDayTxn)
          .map((r) => r['amount_minor']),
      [kes(10000)],
    );
    await db.customStatement(
      'UPDATE money_allocations SET undone_at = 1 WHERE target_kind = '
      "'loan_payment'",
    );
    // Owner decision (23 Dec 2026): version 102 (D5, DB-25) fills
    // reconciliation_items with the savings pockets' typed-balance gaps
    // (phase_d_savings_test.dart); nothing else is in it.
    expect([
      for (final r in await all(db, 'reconciliation_items'))
        if (r['subject_kind'] != 'savings_pocket') r,
    ], isEmpty);
    // 10,000 out: allocations within it, in its currency, once per
    // target while live.
    const allocate =
        'INSERT INTO money_allocations (event_key, transaction_id, '
        'target_kind, target_id, amount_minor, currency, created_at) VALUES '
        "('transaction:' || ?1, ?1, ?2, ?3, ?4, ?5, 0)";
    final t = f.sameDayTxn;
    await db.customStatement(allocate, [t, 'debt', 1, kes(6000), 'KES']);
    await refused(allocate, [t, 'debt', 1, kes(1000), 'KES']);
    await refused(allocate, [t, 'plan_payment', 7, kes(4001), 'KES']);
    await refused(allocate, [t, 'plan_payment', 7, kes(100), 'USD']);
    await refused(allocate, [t, 'unknown_kind', 7, kes(100), 'KES']);
    await refused(allocate, [t, 'plan_payment', 7, 0, 'KES']);
    await refused(
      'INSERT INTO money_allocations (event_key, transaction_id, '
      'target_kind, target_id, amount_minor, currency, created_at) VALUES '
      "('transaction:999999', ?, 'debt', 2, 100, 'KES', 0)",
      [t],
    );
    await db.customStatement(allocate, [
      t,
      'plan_payment',
      7,
      kes(4000),
      'KES',
    ]);
    // Never edited; undone once, then allocated again.
    await refused('UPDATE money_allocations SET amount_minor = 1');
    await db.customStatement(
      "UPDATE money_allocations SET undone_at = 5 WHERE target_kind = 'debt'",
    );
    await refused(
      'UPDATE money_allocations SET undone_at = NULL WHERE target_kind = '
      "'debt'",
    );
    await db.customStatement(allocate, [t, 'debt', 1, kes(6000), 'KES']);
    expect(
      (await all(
        db,
        'money_allocations',
      )).where((r) => r['target_kind'] != 'loan_payment'),
      hasLength(3),
    );

    // In transit: leaves in an outflow, settled by an inflow.
    await refused(
      'INSERT INTO pending_settlements (outflow_id, amount_minor, currency, '
      "created_at) VALUES (?, 100, 'KES', 0)",
      [f.lentTxn],
    );
    await db.customStatement(
      'INSERT INTO pending_settlements (outflow_id, amount_minor, currency, '
      "created_at) VALUES (?, 100, 'KES', 0)",
      [t],
    );
    await refused(
      "UPDATE pending_settlements SET status = 'settled', settled_by_id = ?, "
      'resolved_at = 1',
      [f.sameDayTxn],
    );
    await db.customStatement(
      "UPDATE pending_settlements SET status = 'settled', settled_by_id = ?, "
      'resolved_at = 1',
      [f.lentTxn],
    );
    // An observation is of one account or one debt; an open item is never
    // posted.
    await refused(
      'INSERT INTO balance_observations (at, balance_minor, currency, kind, '
      "recorded_at) VALUES (0, 1, 'KES', 'typed', 0)",
    );
    await db.customStatement(
      'INSERT INTO balance_observations (account_id, at, balance_minor, '
      "currency, kind, recorded_at) VALUES (1, 0, 1, 'KES', 'typed', 0)",
    );
    await refused(
      'INSERT INTO reconciliation_items (subject_kind, subject_id, to_at, '
      'amount_minor, currency, journal_entry_id, created_at) VALUES '
      "('account', 1, 10, 500, 'KES', 1, 0)",
    );
    await db.customStatement(
      'INSERT INTO reconciliation_items (subject_kind, subject_id, to_at, '
      "amount_minor, currency, created_at) VALUES ('account', 1, 10, 500, "
      "'KES', 0)",
    );
    await refused(
      "UPDATE reconciliation_items SET status = 'resolved', resolved_at = 1",
    );
  });

  test('running the step again changes nothing', () async {
    final file = File('${dir.path}/again.sqlite');
    await version100(file);
    var db = AppDatabase(NativeDatabase(file));
    final tables = [
      'savings_readings',
      'loan_payments',
      'transactions',
      'invoice_payments',
      'client_credits',
      'recurring',
      'hour_entries',
    ];
    final before = {for (final t in tables) t: await all(db, t)};
    final violations = await integrityViolations(db);
    final schema = await all(db, 'sqlite_master');
    await db.customStatement('PRAGMA user_version = 100');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    for (final t in tables) {
      expect(await all(db, t), before[t], reason: t);
    }
    expect(await integrityViolations(db), violations);
    expect(await all(db, 'sqlite_master'), schema);
  });

  test('a failing step 101 rolls back whole: version 100, nothing changed, '
      'then upgrades', () async {
    final file = File('${dir.path}/fail.sqlite');
    final f = await version100(file);
    // A table in the way of the rebuild makes the step fail part way,
    // after the hand records were linked.
    var raw = sqlite3.open(file.path)
      ..execute('CREATE TABLE tmp_for_copy_savings_readings (x INTEGER)');
    raw.close();
    final db = AppDatabase(NativeDatabase(file));
    await expectLater(db.customSelect('SELECT 1').get(), throwsA(anything));
    await db.close();
    raw = sqlite3.open(file.path);
    expect(raw.select('PRAGMA user_version').single.values.single, 100);
    expect([
      for (final r in raw.select('PRAGMA table_info(loan_payments)')) r['name'],
    ], isNot(contains('transaction_id')));
    expect(
      raw
          .select(
            "SELECT \"notnull\" AS n FROM pragma_table_info('savings_readings') "
            "WHERE name = 'gap_is_interest'",
          )
          .single['n'],
      1,
    );
    expect(
      raw.select(
        "SELECT 1 FROM sqlite_master WHERE name = 'money_allocations'",
      ),
      isEmpty,
    );
    raw
      ..execute('DROP TABLE tmp_for_copy_savings_readings')
      ..close();
    final again = AppDatabase(NativeDatabase(file));
    addTearDown(again.close);
    expect(await all(again, 'savings_readings'), f.readingsBefore);
    final linked = await again
        .customSelect(
          'SELECT transaction_id AS t FROM loan_payments WHERE id = ?',
          variables: [Variable(f.sameDay)],
        )
        .getSingle();
    expect(linked.data['t'], f.sameDayTxn);
  });
}
