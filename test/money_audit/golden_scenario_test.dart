import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/borrowing_items.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/insights/insights_summary.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/activity/application/activity_providers.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/goals/application/goals_overview_provider.dart';
import 'package:pesaclarity/src/features/plan/application/plan_providers.dart';

import '../domain/fixtures.dart';

/// The golden personal month (audit 02, PF findings). Synthetic data only.
///
/// Opening M-Pesa 10,000; salary 100,000; own transfer to the bank 30,000;
/// rent 20,000; groceries 5,000; a bank loan of 15,000 received; principal
/// 5,000 and interest 500 repaid.
///
/// Expected, by hand: M-Pesa 64,500; bank 30,000; cash 94,500; income
/// 100,000; expenses 25,500 (rent, groceries, loan interest); debt 10,000;
/// net worth 84,500; net income 74,500.
///
/// Expected values are never changed to pass. Assertions that fail on the
/// current code are skipped with the finding id, so CI stays green while the
/// defect is open; remove the skip when the fix lands.
void main() {
  final now = eat(2026, 11, 20, 18);
  final month = YearMonth(2026, 11);
  final from = month.startInstant;
  final to = month.next.startInstant;

  const mpesaExpected = 64500;
  const bankExpected = 30000;
  const cashExpected = 94500;
  const incomeExpected = 100000;
  const expensesExpected = 25500;
  const debtExpected = 10000;
  const netWorthExpected = 84500;
  const netIncomeExpected = 74500;

  late AppDatabase db;
  late ProviderContainer container;
  late int mpesa;
  late int bank;

  Future<int> categoryId(String key) async => (await (db.select(
    db.categories,
  )..where((c) => c.key.equals(key))).getSingle()).id;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(NativeDatabase.memory());
    Future<int> account(String name, AccountType type, String inst, int open) =>
        db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                name: name,
                type: type,
                openingDate: eat(2026, 11, 1, 0),
                openingBalanceMinor: Value(open),
                openingBalanceSource: const Value(BalanceSource.userSet),
                institutionId: Value(inst),
              ),
            );
    mpesa = await account('M-Pesa', AccountType.mpesa, 'mpesa', kes(10000));
    bank = await account('KCB', AccountType.bank, 'kcb', 0);

    final loan = await db
        .into(db.debts)
        .insert(
          DebtsCompanion.insert(
            lender: 'Example Bank',
            type: DebtType.bankLoan,
            startingBalanceMinor: kes(15000),
          ),
        );
    final salary = await categoryId('salary');
    final rent = await categoryId('rent');
    final groceries = await categoryId('groceries');
    final loanCategory = await categoryId('loan_repayment');

    var n = 0;
    TransactionsCompanion tx(
      int accountId,
      DateTime at,
      int amount, {
      TransactionDirection direction = TransactionDirection.outflow,
      required TransactionKind kind,
      int? category,
      int? debtId,
      String? receipt,
      String? name,
      int? interest,
    }) => TransactionsCompanion.insert(
      accountId: accountId,
      occurredAt: at,
      amountMinor: amount,
      direction: direction,
      kind: Value(kind),
      source: TransactionSource.sms,
      categoryOverrideId: Value(category),
      debtId: Value(debtId),
      interestPartMinor: Value(interest),
      counterpartyName: Value(name),
      dedupeKey: Value('golden-${n++}'),
      receiptNo: Value(receipt ?? 'GLD000000$n'),
    );

    await DriftTransactionsRepository(db).addNew([
      tx(
        mpesa,
        eat(2026, 11, 2, 9),
        kes(100000),
        direction: TransactionDirection.inflow,
        kind: TransactionKind.received,
        category: salary,
        name: 'Example Employer',
      ),
      // Own transfer: both sides print one code, so they pair.
      tx(
        mpesa,
        eat(2026, 11, 3, 9),
        kes(30000),
        kind: TransactionKind.paybill,
        receipt: 'GLDXFER001',
        name: 'KCB',
      ),
      tx(
        bank,
        eat(2026, 11, 3, 9, 1),
        kes(30000),
        direction: TransactionDirection.inflow,
        kind: TransactionKind.bank,
        receipt: 'GLDXFER001',
      ),
      tx(
        mpesa,
        eat(2026, 11, 4, 10),
        kes(20000),
        kind: TransactionKind.paybill,
        category: rent,
        name: 'Example Landlord',
      ),
      tx(
        mpesa,
        eat(2026, 11, 5, 17),
        kes(5000),
        kind: TransactionKind.till,
        category: groceries,
        name: 'Example Grocers',
      ),
      // The loan lands in M-Pesa. The only debt-type category is
      // "Loan repayment" (PF-03): with it, the inflow counts as borrowing.
      tx(
        mpesa,
        eat(2026, 11, 6, 11),
        kes(15000),
        direction: TransactionDirection.inflow,
        kind: TransactionKind.received,
        category: loanCategory,
        name: 'Example Bank',
      ),
      // Principal and interest, both linked to the loan; the second is
      // marked as interest (PF-02).
      tx(
        mpesa,
        eat(2026, 11, 15, 9),
        kes(5000),
        kind: TransactionKind.loanRepayment,
        debtId: loan,
        name: 'Example Bank',
      ),
      tx(
        mpesa,
        eat(2026, 11, 15, 9, 1),
        kes(500),
        kind: TransactionKind.loanRepayment,
        debtId: loan,
        name: 'Example Bank',
        interest: kes(500),
      ),
    ]);

    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<T> settled<T>(Future<T> Function() read) async {
    for (var i = 0; i < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await read();
    }
    return read();
  }

  Future<List<LedgerEntry>> entries() =>
      DriftTransactionsRepository(db)
          .ledgerEntries(from: DateTime.utc(2026), to: to);

  Future<LedgerTotals> totals() async => LedgerTotals.of(
    await entries(),
    from: from,
    to: to,
    journal: await settled(
      () => container.read(activityJournalProvider.future),
    ),
  );

  Future<int> heldAt(int id) async {
    final journal = await settled(
      () => container.read(activityJournalProvider.future),
    );
    final openings = await DriftAccountsRepository(db).openings();
    return journal.heldAt(openings.singleWhere((o) => o.id == id), at: now);
  }

  // Home's money block, as homePeriodViewProvider builds it
  // (features/home/application/home_period_providers.dart:31-60). The
  // provider itself waits on settings providers that need the app shell.
  Future<HomePeriodView> homeView() async => HomePeriodView.of(
    await DriftTransactionsRepository(db).ledgerEntries(
      from: month.firstDay.addDays(-31).startInstant,
      to: CalendarDate.local(now).addDays(1).startInstant,
    ),
    period: HomePeriod.thisMonth,
    today: CalendarDate.local(now),
    journal: await settled(
      () => container.read(activityJournalProvider.future),
    ),
  );

  group('golden month: balances (Accounts, Books journal)', () {
    test('the transfer pairs and the loan is borrowing', () async {
      final list = await entries();
      expect(
        list.where((e) => roleOf(e) == LedgerRole.ownTransfer),
        hasLength(2),
      );
      expect(
        list.where((e) => roleOf(e) == LedgerRole.borrowing).single.amountMinor,
        kes(15000),
      );
    });
    test('M-Pesa', () async {
      expect(await heldAt(mpesa), kes(mpesaExpected));
    });
    test('bank', () async {
      expect(await heldAt(bank), kes(bankExpected));
    });
    test('cash across accounts (Accounts / On hand)', () async {
      final onHand = await settled(() => container.read(onHandProvider.future));
      expect(onHand?.accountsMinor, kes(cashExpected));
    });
  });

  group('golden month: flows (Home, Activity, Insights, Plan)', () {
    test('income', () async {
      expect((await totals()).incomeMinor, kes(incomeExpected));
    });

    test('expenses include the loan interest', () async {
      final t = await totals();
      expect(t.spendingMinor + t.feesMinor, kes(expensesExpected));
    });

    test('net income', () async {
      final t = await totals();
      expect(
        t.incomeMinor - t.spendingMinor - t.feesMinor,
        kes(netIncomeExpected),
      );
    });

    test('Home: money in is the salary, never the loan', () async {
      final view = await homeView();
      expect(view.sums.inMinor, kes(incomeExpected));
    });

    test('Home: money out matches expenses', () async {
      final view = await homeView();
      expect(view.sums.outMinor, kes(expensesExpected));
    });

    test('Insights month agrees with the totals', () async {
      final list = await entries();
      final summary = InsightsSummary.of(list, month: month, trendMonths: 1);
      final t = LedgerTotals.of(list, from: from, to: to);
      expect(summary.trend.single.totals.incomeMinor, t.incomeMinor);
      expect(summary.trend.single.totals.incomeMinor, kes(incomeExpected));
    });

    test('Plan: spent across categories matches expenses', () async {
      final plan = await settled(
        () => container.read(planViewProvider(month).future),
      );
      final spent = plan.review.categories.fold(0, (s, c) => s + c.actualMinor);
      expect(spent, kes(expensesExpected));
    });
  });

  group('golden month: debt and net worth (Goals)', () {
    test('debt left is the principal only', () async {
      final goals = await settled(
        () => container.read(goalsOverviewProvider.future),
      );
      expect(goals.debts.remainingMinor, kes(debtExpected));
    });

    test('net worth', () async {
      // The loan's money came in unlinked to the debt typed for it. Until
      // the person says they are the same (Phase 1, NW-1), both count and
      // the money is asked about; nothing is matched by amount.
      final asked = await settled(
        () => container.read(goalsOverviewProvider.future),
      );
      expect(asked.netWorth.outsideDebtsMinor, kes(15000));
      expect(asked.netWorth.valueMinor, kes(netWorthExpected - 15000));

      // "It's the Example Bank loan".
      final debt = await db.select(db.debts).getSingle();
      final money =
          await (db.select(db.transactions)..where(
                (t) =>
                    t.direction.equalsValue(TransactionDirection.inflow) &
                    t.counterpartyName.equals('Example Bank'),
              ))
              .getSingle();
      await linkBorrowing(db, money.id, debt.id);
      container.dispose();
      container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
      );
      final goals = await settled(
        () => container.read(goalsOverviewProvider.future),
      );
      expect(goals.netWorth.outsideDebtsMinor, 0);
      expect(goals.netWorth.valueMinor, kes(netWorthExpected));
      expect(goals.debts.remainingMinor, kes(debtExpected));
    });

    test('net worth change this month is net income', () async {
      // Opening net worth 10,000 (M-Pesa, no debt yet). Change = 74,500.
      final goals = await settled(
        () => container.read(goalsOverviewProvider.future),
      );
      expect(
        goals.netWorth.changeThisMonthMinor,
        kes(netWorthExpected - 10000),
      );
    });
  });

  group('golden month: loan proceeds left uncategorised', () {
    test('a loan credited by the bank is not income', () async {
      // The same loan as most bank SMS deliver it: a bank credit with no
      // category. In Personal it waits for review, never income (PF-01).
      await DriftTransactionsRepository(db).addNew([
        TransactionsCompanion.insert(
          accountId: bank,
          occurredAt: eat(2026, 11, 7, 10),
          amountMinor: kes(15000),
          direction: TransactionDirection.inflow,
          kind: const Value(TransactionKind.bank),
          source: TransactionSource.sms,
          counterpartyName: const Value('Example Bank loan disbursement'),
          dedupeKey: const Value('golden-loan-bank'),
          receiptNo: const Value('GLDLOAN002'),
        ),
      ]);
      final t = LedgerTotals.of(await entries(), from: from, to: to);
      expect(t.incomeMinor, kes(incomeExpected));
    });
  });
}
