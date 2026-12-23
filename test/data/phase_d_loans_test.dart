// Phase D, D2 (DB-1, DB-28, DB-29, DB-30, D14), version 103: each loan is
// its own sub-ledger in the journal. A hand repayment is a money
// allocation (on its transaction, or from outside the app); each debt and
// each lent loan opens with what it stood at; a stated balance is an
// observation, and a gap between it and the journal an open item, never
// posted. Synthetic data.
//
// M-Pesa opens on 1 Sep 2026.
// - Example Bank loan: 50,000; 5,000 repaid from M-Pesa on 10 Oct, 2,000
//   by hand on 15 Oct; the lender says 43,000 on 1 Nov (as the books).
// - Example Sacco: 30,000; the SACCO says 27,000 on 1 Nov (check-off,
//   which writes no repayment).
// - Example Lender: 10,000; 1,000 from M-Pesa on 20 Oct, the same payment
//   also typed by hand and linked to it (counted once).
// - Example Friend borrowed 10,000 by hand on 1 Oct and paid 4,000 back by
//   hand on 5 Nov.
//
// Expected differences from version 102 (the loan registers), one: Example
// Sacco owes 30,000 in the books where the register said 27,000. The
// SACCO's 27,000 is a stated balance, an open item of -3,000 until the
// person explains it (owner decision: SACCO check-off writes no inferred
// repayments). Every other loan is as the register had it.
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/lending_repository.dart';
import 'package:pesaclarity/src/data/repositories/loan_ledger.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import 'old_schema.dart';

final _today = CalendarDate(2026, 12, 1);

Future<void> _seed(AppDatabase db) async {
  final mpesa = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingBalanceMinor: const Value(10000000),
          openingDate: DateTime.utc(2026, 9),
          institutionId: const Value('mpesa'),
        ),
      );
  final debts = DriftDebtsRepository(db);
  final bank = await debts.add(
    DebtsCompanion.insert(
      lender: 'Example Bank loan',
      type: DebtType.bankLoan,
      startingBalanceMinor: 5000000,
    ),
  );
  final sacco = await debts.add(
    DebtsCompanion.insert(
      lender: 'Example Sacco',
      type: DebtType.saccoLoan,
      startingBalanceMinor: 3000000,
    ),
  );
  final lender = await debts.add(
    DebtsCompanion.insert(
      lender: 'Example Lender',
      type: DebtType.bankLoan,
      startingBalanceMinor: 1000000,
    ),
  );
  TransactionsCompanion repaid(int debt, DateTime at, int minor, String r) =>
      TransactionsCompanion.insert(
        accountId: mpesa,
        occurredAt: at,
        amountMinor: minor,
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.loanRepayment),
        source: TransactionSource.sms,
        debtId: Value(debt),
        receiptNo: Value(r),
        dedupeKey: Value('$r|$minor'),
      );
  await DriftTransactionsRepository(db).addNew([
    repaid(bank, DateTime.utc(2026, 10, 10, 6), 500000, 'TKX0000001'),
    repaid(lender, DateTime.utc(2026, 10, 20, 6), 100000, 'TKX0000002'),
  ]);
  await debts.recordPayment(bank, DateTime.utc(2026, 10, 15, 6), 200000);
  await debts.recordPayment(lender, DateTime.utc(2026, 10, 20, 6), 100000);
  await db.customStatement(
    'UPDATE loan_payments SET transaction_id = (SELECT id FROM transactions '
    "WHERE receipt_no = 'TKX0000002') WHERE debt_id = ?",
    [lender],
  );
  await debts.confirmBalance(bank, 4300000, DateTime.utc(2026, 11));
  await debts.confirmBalance(sacco, 2700000, DateTime.utc(2026, 11));
  final lending = DriftLendingRepository(db);
  final friend = await lending.add(
    person: 'Example Friend',
    amountMinor: 1000000,
    lentOn: CalendarDate(2026, 10, 1),
  );
  await lending.recordPayment(friend, DateTime.utc(2026, 11, 5, 6), 400000);
}

/// Each debt as Debts shows it: (lender, owed, register, unexplained).
Future<List<(String, int, int?, int)>> _debts(AppDatabase db) async => [
  for (final d in await DriftDebtsRepository(db).debts(today: _today))
    (d.lender, d.balanceMinor, d.registerBalanceMinor, d.unexplainedMinor),
];

/// The journal's live postings, without ids or times of writing.
Future<List<String>> _postings(AppDatabase db) async => [
  for (final r
      in await db
          .customSelect(
            'SELECT e.source_kind AS k, e.source_id AS s, e.memo AS m, '
            'e.occurred_at AS at, p.account AS a, p.amount_minor AS v '
            'FROM journal_entries e JOIN postings p ON p.entry_id = e.id '
            'WHERE e.reverses IS NULL AND NOT EXISTS (SELECT 1 FROM '
            'journal_entries r WHERE r.reverses = e.id) ORDER BY k, s, m, '
            'at, a, v',
          )
          .get())
    '${r.read<String>('k')} ${r.read<int>('s')} ${r.readNullable<String>('m')}'
        ' ${r.read<int>('at')} ${r.read<String>('a')} ${r.read<int>('v')}',
];

/// The evidence version 103 writes, without ids or times of writing: the
/// live allocations (an allocation undone before the upgrade is history
/// the old file never kept).
Future<List<String>> _evidence(AppDatabase db) async => [
  for (final r
      in await db
          .customSelect(
            "SELECT 'allocation ' || event_key || ' ' || target_kind || ' ' || "
            "target_id || ' ' || amount_minor || ' ' || currency || ' ' || "
            '(undone_at IS NOT NULL) AS x FROM money_allocations WHERE '
            "undone_at IS NULL UNION ALL SELECT 'observation ' || debt_id || "
            "' ' || at || ' ' || "
            "balance_minor || ' ' || kind || ' ' || "
            "COALESCE(transaction_id, '-') FROM balance_observations WHERE "
            "debt_id IS NOT NULL UNION ALL SELECT 'item ' || subject_id || "
            "' ' || to_at || ' ' || amount_minor || ' ' || status FROM "
            "reconciliation_items WHERE subject_kind = 'debt' ORDER BY 1",
          )
          .get())
    r.read<String>('x'),
];

/// Everything the step must leave as the live app writes it.
Future<Object> _figures(AppDatabase db) async {
  await JournalRepository(db).sync();
  final lent = await DriftLendingRepository(db).lent();
  return (
    await _debts(db),
    [
      for (final l in lent)
        (l.status(_today).remainingMinor, l.registerOutstandingMinor),
    ],
    await _postings(db),
    await _evidence(db),
  ).toString();
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  group('each loan is its own sub-ledger', () {
    late AppDatabase db;
    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await _seed(db);
    });
    tearDown(() => db.close());

    test('Debts reads the journal; the one difference from the register is '
        "the SACCO's stated balance, an open item", () async {
      expect(await _debts(db), [
        // 50,000 less 5,000 and 2,000: as the lender says.
        ('Example Bank loan', 4300000, 4300000, 0),
        // The SACCO says 27,000; the books hold 30,000.
        ('Example Sacco', 3000000, 2700000, -300000),
        // 10,000 less the 1,000 typed and read once.
        ('Example Lender', 900000, 900000, 0),
      ]);
      final items = await openDebtItems(db);
      expect(
        [for (final i in items) (i.amountMinor, i.reason)],
        [(-300000, 'Lender says 2700000, the books 3000000 on 2026-11-01')],
      );
    });

    test('each hand repayment is allocated once: on its transaction, or '
        'from outside the app', () async {
      final rows = await db.select(db.moneyAllocations).get();
      final undone = rows
          .singleWhere((r) => r.eventKey == 'outside:loan_payment:2')
          .undoneAt;
      expect(undone, isNotNull);
      expect(
        [for (final r in rows) (r.eventKey, r.amountMinor, r.undoneAt)]
          ..sort((a, b) => a.$1.compareTo(b.$1)),
        [
          ('outside:loan_payment:1', 200000, null),
          // Typed first as paid from outside, then linked to its
          // transaction: that allocation is undone, never edited.
          ('outside:loan_payment:2', 100000, undone),
          ('outside:loan_payment:3', 400000, null),
          ('transaction:2', 100000, null),
        ],
      );
    });

    test('Owed to you holds the 10,000 lent by hand less the 4,000 paid '
        'back: 6,000', () async {
      final ledgers = (await readLoanSubLedgers(db))!;
      final loan = (await DriftLendingRepository(db).lent()).single;
      expect(ledgers.outstanding(loan.id), 600000);
      expect(loan.status(_today).remainingMinor, 600000);
      expect(loan.registerOutstandingMinor, 600000);
    });

    test('a repayment that explains the gap closes the item, kept with its '
        'reason', () async {
      final sacco = (await _debts(db))
          .indexWhere((d) => d.$1 == 'Example Sacco');
      final id = (await DriftDebtsRepository(
        db,
      ).debts(today: _today))[sacco].id;
      // The 3,000 check-off, recorded by the person as paid outside.
      await DriftDebtsRepository(db)
          .recordPayment(id, DateTime.utc(2026, 10, 31, 6), 300000);
      await JournalRepository(db).sync();
      // 30,000 less 3,000: 27,000 in the books. The register counts only
      // what was repaid after its stated 27,000 of 1 Nov, so it agrees.
      expect((await _debts(db))[sacco], ('Example Sacco', 2700000, 2700000, 0));
      final item = await (db.select(
        db.reconciliationItems,
      )..where((r) => r.subjectKind.equals(debtSubject))).getSingle();
      expect(item.status, 'dismissed');
      expect(item.amountMinor, -300000);
      expect(item.reason, 'No longer a difference: the books now agree');
    });
  });

  group('the version 103 step', () {
    late Directory dir;
    late File file;
    late Object before;
    setUp(() async {
      dir = Directory.systemTemp.createTempSync('v103_d2');
      file = File('${dir.path}/space.sqlite');
      final db = AppDatabase(NativeDatabase(file));
      await _seed(db);
      before = await _figures(db);
      // As version 102 left it: no allocations, observations, debt items
      // or loan openings.
      await takeBack(db, 102);
      await db.close();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('a version-102 file replays to the same postings, evidence and '
        'figures (expected difference: the SACCO, listed above)', () async {
      final s = raw.sqlite3.open(file.path);
      expect(
        s.select('SELECT count(*) AS n FROM money_allocations').first['n'],
        0,
      );
      expect(
        s
            .select(
              'SELECT count(*) AS n FROM journal_entries WHERE source_kind '
              "= 'loanOpening'",
            )
            .first['n'],
        0,
      );
      s.close();
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await _figures(db), before);
    });

    test('running the step again changes nothing (idempotent)', () async {
      var db = AppDatabase(NativeDatabase(file));
      final first = await _figures(db);
      final allocations = await db.select(db.moneyAllocations).get();
      final observations = await db.select(db.balanceObservations).get();
      await db.customStatement('PRAGMA user_version = 102');
      await db.close();
      db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await db.select(db.moneyAllocations).get(), allocations);
      expect(await db.select(db.balanceObservations).get(), observations);
      expect(await _figures(db), first);
    });

    test('a step that fails part way leaves the file at version 102; a run '
        'after succeeds', () async {
      final s = raw.sqlite3.open(file.path);
      s.execute(
        'CREATE TRIGGER fail_once BEFORE INSERT ON balance_observations '
        "BEGIN SELECT RAISE(ABORT, 'injected'); END",
      );
      s.close();
      final failed = AppDatabase(NativeDatabase(file));
      await expectLater(
        failed.customSelect('SELECT 1').get(),
        throwsA(anything),
      );
      await failed.close();
      final check = raw.sqlite3.open(file.path);
      expect(check.select('PRAGMA user_version').first.values.first, 102);
      // The allocations written before the failure went with it.
      expect(
        check.select('SELECT count(*) AS n FROM money_allocations').first['n'],
        0,
      );
      expect(
        check
            .select(
              'SELECT count(*) AS n FROM sqlite_master WHERE name = '
              "'loan_payments_allocation_insert'",
            )
            .first['n'],
        0,
      );
      check.execute('DROP TRIGGER fail_once');
      check.close();
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      expect(await _figures(db), before);
      final v = await db.customSelect('PRAGMA user_version').getSingle();
      expect(v.read<int>('user_version'), AppDatabase.latestSchemaVersion);
    });
  });
}
