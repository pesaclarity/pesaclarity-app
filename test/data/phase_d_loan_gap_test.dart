// Phase D, D2, version 103, owner decision (24 Dec 2026): a lender's stated
// balance that differs from what the person's records add up to. Debts,
// Goals' net worth, the query layer and Ask show the lender's figure, as
// version 102 did; the gap is one open reconciliation item, asked on the
// loan as "Repaid outside messages?". Synthetic data.
//
// M-Pesa opens with 50,000 and Example SACCO with 30,000 of deposits on
// 1 Sep 2026. The SACCO lends 20,000 the same day, repaid by check-off.
// - 10 Oct: 2,500 paid to the loan from M-Pesa (a message).
// - 30 Nov: the SACCO says 12,000 is owed. The check-off took 5,500 from
//   salary, with no message: the records add up to 20,000 - 2,500 =
//   17,500.
// November is closed; today is 15 Dec 2026.
//
// Version 102 showed (worked out by hand):
// - Debts: the SACCO's 12,000 (its stated balance, nothing repaid since).
// - Net worth: 47,500 in M-Pesa + 30,000 in the SACCO - 12,000 = 65,500.
// - Home this month: nothing in or out (no December transactions).
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/loan_ledger.dart';
import 'package:pesaclarity/src/data/repositories/sacco_links.dart';
import 'package:pesaclarity/src/data/repositories/sacco_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/ask/application/ask_providers.dart';
import 'package:pesaclarity/src/features/debts/application/debts_overview_provider.dart';
import 'package:pesaclarity/src/features/goals/application/goals_overview_provider.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';
import 'package:pesaclarity/src/features/ledger/application/ledger_queries_providers.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import '../domain/fixtures.dart';
import 'old_schema.dart';

final _now = eat(2026, 12, 15, 9);

/// The lender's figure, as version 102 showed it.
final _lender = kes(12000);

/// What the records add up to: 20,000 less the 2,500 from M-Pesa.
final _records = kes(17500);

/// 47,500 + 30,000 - 12,000.
final _netWorth = kes(65500);

Future<int> _seed(AppDatabase db) async {
  final mpesa = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingBalanceMinor: Value(kes(50000)),
          openingDate: eat(2026, 9, 1, 0),
          institutionId: const Value('mpesa'),
        ),
      );
  final saccos = SaccoRepository(db);
  final sacco = await saccos.add(
    name: 'Example SACCO',
    currency: 'KES',
    depositsMinor: kes(30000),
    sharesMinor: 0,
    at: eat(2026, 9, 1, 0),
    loan: SaccoLoanInput(
      owedMinor: kes(20000),
      monthlyMinor: kes(2500),
      checkOffDay: 28,
    ),
  );
  final debt = (await saccoDetailsOf(db, sacco))!.loanDebtId!;
  await DriftTransactionsRepository(db).addNew([
    TransactionsCompanion.insert(
      accountId: mpesa,
      occurredAt: eat(2026, 10, 10, 9),
      amountMinor: kes(2500),
      direction: TransactionDirection.outflow,
      kind: const Value(TransactionKind.loanRepayment),
      source: TransactionSource.sms,
      debtId: Value(debt),
      receiptNo: const Value('TKX0000101'),
      dedupeKey: const Value('TKX0000101|250000'),
    ),
  ]);
  // The SACCO's statement: 12,000 owed. The check-off writes nothing.
  await saccos.setLoan(
    sacco,
    SaccoLoanInput(
      owedMinor: kes(12000),
      monthlyMinor: kes(2500),
      checkOffDay: 28,
    ),
    eat(2026, 11, 30, 9),
  );
  await db
      .into(db.periodCloses)
      .insert(
        PeriodClosesCompanion.insert(
          period: '2026-11',
          closedAt: eat(2026, 12, 1, 9),
          snapshotJson: '{}',
        ),
      );
  return debt;
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory dir;
  late AppDatabase db;
  late ProviderContainer container;
  late int debt;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('v103_loan_gap');
    final file = File('${dir.path}/space.sqlite');
    final made = AppDatabase(NativeDatabase(file));
    debt = await _seed(made);
    // As version 102 left it: the SACCO's 12,000 on the debt, no
    // observation, item or loan opening.
    await takeBack(made, 102);
    await made.close();
    final s = raw.sqlite3.open(file.path);
    expect(
      s.select('SELECT balance_minor AS b FROM debts WHERE id = ?', [
        debt,
      ]).single['b'],
      _lender,
    );
    expect(
      s.select('SELECT count(*) AS n FROM balance_observations').single['n'],
      0,
    );
    s.close();
    db = AppDatabase(NativeDatabase(file));
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  });

  Future<T> read<T>(ProviderListenable<Future<T>> p) async {
    container.listen(p, (_, _) {});
    return container.read(p);
  }

  /// What every surface shows for what is owed, and net worth.
  Future<void> showsTheLendersFigure() async {
    final today = CalendarDate.local(_now);
    final shown = (await DriftDebtsRepository(db).debts(today: today)).single;
    expect(shown.balanceMinor, _lender);
    expect((await read(debtsOverviewProvider.future)).owed.totalMinor, _lender);
    final goals = await read(goalsOverviewProvider.future);
    expect(goals.netWorth.debtsMinor, _lender);
    expect(goals.owed.totalMinor, _lender);
    expect(goals.netWorth.valueMinor, _netWorth);
    final ask = container.read(askDataSourceProvider);
    expect((await ask.debts()).fold(0, (s, l) => s + l.amountMinor), _lender);
    final queries = await read(ledgerQueriesProvider.future);
    final scope = FinancialScope.month(
      container.read(activeSpaceIdProvider),
      today.yearMonth,
    );
    // As Goals hands it the debts (goalsOverviewProvider).
    expect(
      queries
          .debt(
            scope,
            registers: LoanRegisters(debtsOwedMinor: shown.balanceMinor),
          )
          .value,
      _lender,
    );
    // Home has no debt figure; its month moves by nothing either way.
    final home = await read(
      homePeriodViewProvider(HomePeriod.thisMonth).future,
    );
    expect(home.sums.inMinor, 0);
    expect(home.sums.outMinor, 0);
  }

  Future<List<ReconciliationItemRow>> items() => (db.select(
    db.reconciliationItems,
  )..where((r) => r.subjectKind.equals(debtSubject))).get();

  test('a version-102 file upgrades to the same figures: the lender\'s '
      '12,000 everywhere, and one open item for the 5,500', () async {
    final v = await db.customSelect('PRAGMA user_version').getSingle();
    expect(v.read<int>('user_version'), AppDatabase.latestSchemaVersion);
    await showsTheLendersFigure();
    final shown = (await DriftDebtsRepository(
      db,
    ).debts(today: CalendarDate.local(_now))).single;
    expect(shown.recordsBalanceMinor, _records);
    expect(shown.unexplainedMinor, _lender - _records);
    expect(shown.gapItemId, isNotNull);
    expect(shown.gapDisputed, isFalse);
    final open = await openDebtItems(db);
    expect(
      [for (final i in open) (i.subjectId, i.amountMinor)],
      [(debt, -kes(5500))],
    );
    expect((await readLoanSubLedgers(db))!.owed(debt), _records);
  });

  test('Yes: the records agree at 12,000, with one correction dated in '
      'the open month; nothing shown changes', () async {
    await DriftDebtsRepository(db)
        .answerGap(debt, repaidOutside: true, at: _now);

    expect((await readLoanSubLedgers(db))!.owed(debt), _lender);
    await showsTheLendersFigure();
    final shown = (await DriftDebtsRepository(
      db,
    ).debts(today: CalendarDate.local(_now))).single;
    expect(shown.recordsBalanceMinor, _lender);
    expect(shown.gapItemId, isNull);
    expect(shown.unexplainedMinor, 0);

    final item = (await items()).single;
    expect(item.status, 'resolved');
    expect(item.resolution, 'missing_transaction');
    expect(item.resolvedBy, 'person');
    final entry = await (db.select(
      db.journalEntries,
    )..where((e) => e.id.equals(item.journalEntryId!))).getSingle();
    expect(entry.sourceKind, JournalSource.loanCorrection);
    expect(entry.sourceId, item.id);
    // 15 Dec: December is open; November, closed, is not written into.
    expect(entry.occurredAt.isAtSameMomentAs(_now), isTrue);
    expect(CalendarDate.local(entry.occurredAt).yearMonth, YearMonth(2026, 12));
    final postings = await (db.select(
      db.postings,
    )..where((p) => p.entryId.equals(entry.id))).get();
    expect(
      {for (final p in postings) p.account: p.amountMinor},
      {
        BookAccount.borrowed.key: kes(5500),
        BookAccount.outsideTheApp.key: -kes(5500),
      },
    );
    // Answered once: a second answer is refused.
    await expectLater(
      DriftDebtsRepository(db).answerGap(debt, repaidOutside: true, at: _now),
      throwsStateError,
    );
  });

  test('No: the lender\'s 12,000 still shows, with the records\' 17,500 '
      'beside it; nothing is posted', () async {
    await readLoanSubLedgers(db);
    final before = await db.select(db.journalEntries).get();
    await DriftDebtsRepository(db)
        .answerGap(debt, repaidOutside: false, at: _now);

    await showsTheLendersFigure();
    final shown = (await DriftDebtsRepository(
      db,
    ).debts(today: CalendarDate.local(_now))).single;
    expect(shown.gapDisputed, isTrue);
    expect(shown.gapItemId, isNull);
    expect(shown.recordsBalanceMinor, _records);
    final item = (await items()).single;
    expect(item.status, 'dismissed');
    expect(item.resolvedBy, 'person');
    expect(item.reason, debtDisputedReason);
    expect(item.amountMinor, -kes(5500));
    expect(
      (await db.select(db.journalEntries).get()).where(
        (e) => e.sourceKind == JournalSource.loanCorrection,
      ),
      isEmpty,
    );
    expect((await db.select(db.journalEntries).get()).length, before.length);
  });
}
