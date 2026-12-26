// Version 100: how each own-transfer pair was proven (audits C1, C8), what
// the person deleted (A13), and the rules the money tables keep themselves
// (DB review T1). On upgrade nothing stored changes: every pair kept so far
// is legacy and stays paired, a guess among them still asked about; what
// Recently deleted keeps becomes a tombstone; rows that already break a
// rule stay as they are and are listed, and only a new write that would
// break one is refused. Plan keeps its own rules the same way (P7, P8):
// one Uncategorised snapshot a month, one live payment per bill and due
// date, one live payment per matched transaction, matched to one that
// exists. Synthetic data.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/integrity_triggers.dart';
import 'package:pesaclarity/src/data/repositories/own_moves.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/ledger/own_transfers.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../domain/fixtures.dart';
import 'links_and_foundations_schema_test.dart' show v101Downgrades;

/// Takes a current file back to version 99.
final v100Downgrades = [
  for (final trigger in integrityTriggers) 'DROP TRIGGER IF EXISTS $trigger',
  for (final index in integrityIndexes) 'DROP INDEX IF EXISTS $index',
  'DROP INDEX IF EXISTS transactions_transfer_pair',
  'DROP INDEX IF EXISTS tombstones_message',
  'DROP INDEX IF EXISTS tombstones_twin',
  'DROP INDEX IF EXISTS tombstones_receipt',
  'DROP TABLE IF EXISTS tombstones',
  'DROP TABLE IF EXISTS transfer_evidence',
];

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('v100'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<int> account(AppDatabase db, String name, AccountType type) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          openingDate: eat(2026, 10, 1),
        ),
      );

  Future<int> move(
    AppDatabase db,
    int accountId,
    int amount, {
    required bool out,
    String? receipt,
    String? hash,
    TransactionKind kind = TransactionKind.bank,
    int minute = 0,
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: accountId,
          occurredAt: eat(2026, 11, 14, 10, minute),
          amountMinor: amount,
          direction: out
              ? TransactionDirection.outflow
              : TransactionDirection.inflow,
          kind: Value(kind),
          source: TransactionSource.sms,
          receiptNo: Value(receipt),
          messageHash: Value(hash),
        ),
      );

  Future<void> pair(AppDatabase db, int out, int into) async {
    await db.customStatement(
      'UPDATE transactions SET transfer_pair_id = ? WHERE id = ?',
      [into, out],
    );
    await db.customStatement(
      'UPDATE transactions SET transfer_pair_id = ? WHERE id = ?',
      [out, into],
    );
  }

  Future<List<Map<String, Object?>>> all(
    AppDatabase db,
    String table,
  ) async => [
    for (final r
        in await db.customSelect('SELECT * FROM $table ORDER BY rowid').get())
      r.data,
  ];

  /// A version-99 file: a pair guessed from amount and time, a pair by
  /// one code, a message transaction the person deleted, and rows that
  /// break each new rule, written before the rules existed.
  Future<
    ({
      int guessOut,
      int guessIn,
      int codeOut,
      int codeIn,
      int negative,
      int dangling,
      List<int> sharing,
      List<int> records,
      List<int> reversals,
      List<int> snapshots,
      List<int> sameDue,
      List<int> sameMatch,
      int lostMatch,
      int bill,
      int matchedTo,
      List<Map<String, Object?>> before,
      List<Map<String, Object?>> plan,
    })
  >
  version99(File file) async {
    final db = AppDatabase(NativeDatabase(file));
    final mpesa = await account(db, 'EXAMPLE M-Pesa', AccountType.mpesa);
    final bank = await account(db, 'EXAMPLE Bank', AccountType.bank);
    final guessOut = await move(
      db,
      mpesa,
      kes(5000),
      out: true,
      kind: TransactionKind.sent,
    );
    final guessIn = await move(db, bank, kes(4950), out: false, minute: 15);
    final codeOut = await move(
      db,
      bank,
      kes(800),
      out: true,
      receipt: 'TSTC01',
    );
    final codeIn = await move(
      db,
      mpesa,
      kes(800),
      out: false,
      receipt: 'TSTC01',
      kind: TransactionKind.received,
    );
    final deleted = await move(
      db,
      mpesa,
      kes(1000),
      out: true,
      receipt: 'TST0000001',
      hash: 'hash-deleted',
      kind: TransactionKind.till,
    );
    await TransactionEdits(
      db,
      DriftTransactionsRepository(db),
    ).delete(deleted, reason: 'test');
    for (final s in [...v101Downgrades, ...v100Downgrades]) {
      await db.customStatement(s);
    }
    await pair(db, guessOut, guessIn);
    await pair(db, codeOut, codeIn);
    // Rows that break a version-100 rule, as an older app could write.
    final negative = await move(db, bank, -kes(100), out: true);
    final dangling = await move(db, bank, kes(100), out: true);
    await db.customStatement(
      'UPDATE transactions SET lent_loan_id = 999 WHERE id = ?',
      [dangling],
    );
    final a = await move(db, bank, kes(300), out: true);
    final b = await move(db, mpesa, kes(300), out: false);
    final c = await move(db, bank, kes(300), out: true, minute: 1);
    await pair(db, a, b);
    await db.customStatement(
      'UPDATE transactions SET transfer_pair_id = ? WHERE id = ?',
      [b, c],
    );
    final records = <int>[];
    for (var i = 0; i < 2; i++) {
      records.add(
        await db
            .into(db.quickRecords)
            .insert(
              QuickRecordsCompanion.insert(
                kind: QuickRecordKind.gotPaid,
                at: eat(2026, 11, 14),
                amountMinor: kes(300),
                method: SalePaymentMethod.mpesa,
                transactionId: Value(b),
              ),
            ),
      );
    }
    final entry = await db
        .into(db.journalEntries)
        .insert(
          JournalEntriesCompanion.insert(
            occurredAt: eat(2026, 11, 14),
            sourceKind: JournalSource.transaction,
            sourceId: a,
            recordedAt: eat(2026, 11, 14),
          ),
        );
    final reversals = <int>[];
    for (var i = 0; i < 2; i++) {
      reversals.add(
        await db
            .into(db.journalEntries)
            .insert(
              JournalEntriesCompanion.insert(
                occurredAt: eat(2026, 11, 14),
                sourceKind: JournalSource.transaction,
                sourceId: a,
                reverses: Value(entry),
                recordedAt: eat(2026, 11, 14),
              ),
            ),
      );
    }
    // Plan rows that break a rule: two Uncategorised snapshots for one
    // month, a bill marked paid twice for one due date, one transaction
    // matched to two payments, and one matched to a transaction not there.
    final category = (await db.select(db.categories).get()).first.id;
    final bill = await DriftPlanRepository(db).saveRecurring(
      name: 'EXAMPLE rent',
      categoryId: category,
      amountMinor: kes(3000),
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 10, 1),
    );
    final snapshots = [
      for (var i = 0; i < 2; i++)
        await db
            .into(db.budgetSnapshots)
            .insert(
              BudgetSnapshotsCompanion.insert(
                month: 202610,
                plannedMinor: 0,
                actualMinor: kes(10 + i),
                frozenAt: eat(2026, 11, 1),
              ),
            ),
    ];
    Future<int> paid(DateTime due, {String status = 'waiting', int? matched}) =>
        db
            .into(db.planPayments)
            .insert(
              PlanPaymentsCompanion.insert(
                recurringId: bill,
                dueOn: due,
                amountMinor: kes(3000),
                paidOn: due,
                status: Value(status),
                matchedTransactionId: Value(matched),
                createdAt: eat(2026, 11, 14),
              ),
            );
    final sameDue = [
      await paid(DateTime.utc(2026, 11)),
      await paid(DateTime.utc(2026, 11)),
    ];
    final sameMatch = [
      await paid(DateTime.utc(2026, 12), status: 'matched', matched: a),
      await paid(DateTime.utc(2027), status: 'matched', matched: a),
    ];
    final lostMatch = await paid(
      DateTime.utc(2027, 2),
      status: 'matched',
      matched: 9999,
    );
    final before = await all(db, 'transactions');
    final plan = [
      ...await all(db, 'budget_snapshots'),
      ...await all(db, 'plan_payments'),
    ];
    await db.customStatement('PRAGMA user_version = 99');
    await db.close();
    return (
      guessOut: guessOut,
      guessIn: guessIn,
      codeOut: codeOut,
      codeIn: codeIn,
      negative: negative,
      dangling: dangling,
      sharing: [a, c],
      records: records,
      reversals: reversals,
      snapshots: snapshots,
      sameDue: sameDue,
      sameMatch: sameMatch,
      lostMatch: lostMatch,
      bill: bill,
      matchedTo: a,
      before: before,
      plan: plan,
    );
  }

  test('a version-99 file keeps every row; pairs become legacy and the '
      'guess is still asked about', () async {
    final file = File('${dir.path}/old.sqlite');
    final f = await version99(file);
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.data.values.single, AppDatabase.latestSchemaVersion);
    // Nothing stored changes: no pair undone, no row rewritten.
    expect(await all(db, 'transactions'), f.before);
    expect([
      ...await all(db, 'budget_snapshots'),
      ...await all(db, 'plan_payments'),
    ], f.plan);
    final evidence = await readPairEvidence(db);
    expect(evidence[TransferPair(f.guessOut, f.guessIn)], PairEvidence.legacy);
    expect(evidence[TransferPair(f.codeOut, f.codeIn)], PairEvidence.legacy);
    // The guessed pair stays visible for the person to confirm or undo;
    // the coded one is proven and never asked about.
    final questions = await ownMoveQuestions(db);
    expect(questions.keys, containsAll([f.guessOut, f.guessIn]));
    expect(questions.keys, isNot(contains(f.codeOut)));
  });

  test('what Recently deleted keeps becomes a tombstone', () async {
    final file = File('${dir.path}/tomb.sqlite');
    await version99(file);
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final kept = await db.select(db.tombstones).get();
    expect(kept, hasLength(1));
    expect(kept.single.messageHash, 'hash-deleted');
    expect(kept.single.receiptNo, 'TST0000001');
    final mpesa = (await db.select(db.accounts).get()).first.id;
    // Read again: never added back.
    final added = await DriftTransactionsRepository(db).addNew([
      TransactionsCompanion.insert(
        accountId: mpesa,
        occurredAt: eat(2026, 11, 14, 10),
        amountMinor: kes(1000),
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.till),
        source: TransactionSource.sms,
        receiptNo: const Value('TST0000001'),
        messageHash: const Value('hash-deleted'),
      ),
    ]);
    expect(added, 0);
  });

  test('rows that already break a rule stay as they are and are listed; '
      'only a new write that breaks one is refused', () async {
    final file = File('${dir.path}/rules.sqlite');
    final f = await version99(file);
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    final found = await integrityViolations(db);
    expect(found, {
      'journal_entries_reversed_once': f.reversals,
      'transactions_amount_not_negative': [f.negative],
      'transactions_lent_loan_exists': [f.dangling],
      'transactions_one_partner': [f.sharing.first, f.sharing.last],
      // Version 101's rule (DB-10): the second row points at a transaction
      // that is paired with another, so the pair is not symmetric. Listed,
      // never rewritten.
      'transactions_pair_symmetric': [f.sharing.last],
      'quick_records_one_per_transaction': f.records,
      'budget_snapshots_one_uncategorised': f.snapshots,
      'plan_payments_one_live_per_due': f.sameDue,
      'plan_payments_one_per_transaction': f.sameMatch,
      'plan_payments_match_exists': [f.lostMatch],
    });
    // Editing something else on such a row still works.
    await (db.update(db.transactions)..where((t) => t.id.equals(f.negative)))
        .write(const TransactionsCompanion(item: Value('EXAMPLE note')));
    await db.customStatement(
      'UPDATE transactions SET amount_minor = amount_minor WHERE id = ?',
      [f.negative],
    );
    // A new write that breaks a rule is refused.
    await expectLater(
      db.customStatement(
        'UPDATE transactions SET amount_minor = -5 WHERE id = ?',
        [f.dangling],
      ),
      throwsA(anything),
    );
    await expectLater(
      db.customStatement(
        'UPDATE transactions SET lent_loan_id = 998 WHERE id = ?',
        [f.negative],
      ),
      throwsA(anything),
    );
  });

  test("Plan's duplicates stay and are listed; a new one is refused", () async {
    final file = File('${dir.path}/plan.sqlite');
    final f = await version99(file);
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    Future<void> refused(String sql, [List<Object?> args = const []]) =>
        expectLater(db.customStatement(sql, args), throwsA(anything));

    // A third Uncategorised row for that month, or a second for another.
    const snapshot =
        'INSERT INTO budget_snapshots (month, category_id, planned_minor, '
        'actual_minor, frozen_at) VALUES (?, NULL, 0, 100, 0)';
    await refused(snapshot, [202610]);
    await db.customStatement(snapshot, [202611]);
    await refused(snapshot, [202611]);
    // A third live payment for the bill and due date; an undone one is
    // kept as history and may be put back only where none is live.
    const payment =
        'INSERT INTO plan_payments (recurring_id, due_on, amount_minor, '
        'paid_on, status, matched_transaction_id, created_at, undone_at) '
        'VALUES (?, ?, 300000, ?, ?, ?, 0, ?)';
    final november = DateTime.utc(2026, 11).millisecondsSinceEpoch ~/ 1000;
    final march = DateTime.utc(2027, 3).millisecondsSinceEpoch ~/ 1000;
    await refused(payment, [f.bill, november, november, 'waiting', null, null]);
    await db.customStatement(payment, [
      f.bill,
      november,
      november,
      'waiting',
      null,
      1,
    ]);
    await db.customStatement(payment, [
      f.bill,
      march,
      march,
      'waiting',
      null,
      null,
    ]);
    await refused(payment, [f.bill, march, march, 'waiting', null, null]);
    await refused(
      'UPDATE plan_payments SET undone_at = NULL WHERE undone_at = 1',
    );
    // The transaction already matched twice is matched to no third, and
    // nothing is matched to a transaction that is not there.
    final waiting = f.sameDue.first;
    await refused(
      "UPDATE plan_payments SET status = 'matched', "
      'matched_transaction_id = ? WHERE id = ?',
      [f.matchedTo, waiting],
    );
    await refused(
      "UPDATE plan_payments SET status = 'matched', "
      'matched_transaction_id = 9998 WHERE id = ?',
      [waiting],
    );
    // Editing something else on such a row still works.
    for (final id in [...f.sameDue, ...f.sameMatch, f.lostMatch]) {
      await db.customStatement(
        "UPDATE plan_payments SET note = 'EXAMPLE note' WHERE id = ?",
        [id],
      );
    }
    await db.customStatement(
      'UPDATE budget_snapshots SET actual_minor = 0 WHERE id = ?',
      [f.snapshots.last],
    );
    // Undoing one of two payments for a transaction is always allowed.
    await db.customStatement(
      'UPDATE plan_payments SET undone_at = 1 WHERE id = ?',
      [f.sameMatch.last],
    );
  });

  test('running the step again changes nothing', () async {
    final file = File('${dir.path}/again.sqlite');
    final f = await version99(file);
    var db = AppDatabase(NativeDatabase(file));
    await TransactionEdits(
      db,
      DriftTransactionsRepository(db),
    ).delete(f.codeIn, reason: 'test');
    final evidence = await all(db, 'transfer_evidence');
    final tombstones = await all(db, 'tombstones');
    final transactions = await all(db, 'transactions');
    final plan = [
      ...await all(db, 'budget_snapshots'),
      ...await all(db, 'plan_payments'),
    ];
    final violations = await integrityViolations(db);
    await db.customStatement('PRAGMA user_version = 99');
    await db.close();
    db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await all(db, 'transfer_evidence'), evidence);
    expect(await all(db, 'tombstones'), tombstones);
    expect(await all(db, 'transactions'), transactions);
    expect([
      ...await all(db, 'budget_snapshots'),
      ...await all(db, 'plan_payments'),
    ], plan);
    expect(await integrityViolations(db), violations);
  });
}
