// LedgerQueries (doc 20 §7): one query layer over the full journal.
//
// Synthetic November, figures worked out by hand:
// - M-Pesa opens with 2,000 and KCB with 10,000 (1 October).
// - 2 Nov: salary 50,000 into KCB.
// - 3 Nov: KCB sends M-Pesa 20,000, fee 30 (an own transfer, paired).
// - 4 Nov: rent 12,000 by paybill from M-Pesa.
// - A bank loan of 100,000; the lender's statement of 10 Nov says
//   101,000: 1,000 of interest, on no account (an adjustment entry).
//
// The whole space: income 50,000, money in 50,000, spending 12,000 + 1,000
// = 13,000, charges 30, money out 13,030. M-Pesa holds 2,000 + 20,000 -
// 12,000 = 10,000; KCB 10,000 + 50,000 - 20,000 - 30 = 39,970.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/ledger/application/ledger_queries_providers.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late int mpesa;
  late int kcb;
  final november = YearMonth(2026, 11);

  setUp(() async {
    db = openTestDatabase();
    Future<int> account(String name, AccountType type, int opening) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: type,
            openingDate: eat(2026, 10, 1, 0),
            openingBalanceMinor: Value(opening),
          ),
        );
    mpesa = await account('Test M-Pesa', AccountType.mpesa, kes(2000));
    kcb = await account('Test KCB', AccountType.bank, kes(10000));
    final salary = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Test salary',
            type: CategoryType.income,
          ),
        );
    final rent = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Test rent',
            type: CategoryType.expense,
          ),
        );
    Future<int> add(
      int account,
      int day,
      int amount,
      TransactionDirection direction,
      TransactionKind kind, {
      int fee = 0,
      int? filedAs,
    }) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: eat(2026, 11, day, 10),
            amountMinor: amount,
            direction: direction,
            kind: Value(kind),
            feeMinor: Value(fee),
            categoryOverrideId: Value(filedAs),
            source: TransactionSource.sms,
          ),
        );
    const out = TransactionDirection.outflow;
    const inn = TransactionDirection.inflow;
    await add(kcb, 2, kes(50000), inn, TransactionKind.bank, filedAs: salary);
    final sent = await add(
      kcb,
      3,
      kes(20000),
      out,
      TransactionKind.bank,
      fee: kes(30),
    );
    final got = await add(mpesa, 3, kes(20000), inn, TransactionKind.received);
    await (db.update(db.transactions)..where((t) => t.id.equals(sent))).write(
      TransactionsCompanion(transferPairId: Value(got)),
    );
    await (db.update(db.transactions)..where((t) => t.id.equals(got))).write(
      TransactionsCompanion(transferPairId: Value(sent)),
    );
    await add(
      mpesa,
      4,
      kes(12000),
      out,
      TransactionKind.paybill,
      filedAs: rent,
    );
    final debts = DriftDebtsRepository(db);
    final loan = await debts.add(
      DebtsCompanion.insert(
        lender: 'Example bank loan',
        type: DebtType.bankLoan,
        startingBalanceMinor: kes(100000),
        currency: const Value('KES'),
      ),
    );
    await debts.addInterestAdjustment(
      loan,
      await debts.loanCheck(
        loan,
        lenderBalanceMinor: kes(101000),
        statementDate: CalendarDate(2026, 11, 10),
      ),
      reason: 'Interest the app had not recorded',
      at: eat(2026, 11, 11),
    );

    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => eat(2026, 11, 28, 7)),
      ],
    );
    container.listen(ledgerQueriesProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<LedgerQueries> queries() =>
      container.read(ledgerQueriesProvider.future);

  FinancialScope scope({
    AccountScope accounts = AccountScope.all,
    Basis basis = Basis.accrual,
    ReconFilter recon = ReconFilter.all,
  }) => FinancialScope.month(
    'personal',
    november,
    accounts: accounts,
    basis: basis,
    recon: recon,
  );

  test('the whole space reads the full journal, adjustments once', () async {
    final q = await queries();
    final all = scope();
    expect(q.income(all).value, kes(50000));
    expect(q.moneyIn(all).value, kes(50000));
    // Loan interest is a financial cost, never spending (HX-35; was:
    // spending 12,000 + 1,000 of interest, charges 30).
    expect(q.spending(all).value, kes(12000));
    expect(q.charges(all).value, kes(30 + 1000));
    // D-40 rule change: was kes(13030) (accrued interest counted as money
    // out). The 1,000 of interest added moved no money; it stays in
    // charges above.
    expect(q.moneyOut(all).value, kes(12030));
    expect(q.cash(all).value, kes(10000 + 39970));
    expect(
      q.cash(scope(accounts: AccountScope.ids({mpesa}))).value,
      kes(10000),
    );
    expect(q.income(all).incomplete, isEmpty);
  });

  test('every result is identical when read twice at one generation', () async {
    final first = await queries();
    final second = await queries();
    final s = scope();
    const registers = LoanRegisters(debtsOwedMinor: 10100000);
    expect(second.generation, first.generation);
    expect(second.totals(s), first.totals(s));
    for (final read in <LedgerFigure<Object?> Function(LedgerQueries)>[
      (q) => q.income(s),
      (q) => q.moneyIn(s),
      (q) => q.spending(s),
      (q) => q.moneyOut(s),
      (q) => q.charges(s),
      (q) => q.cash(s),
      (q) => q.debt(s, registers: registers),
      (q) => q.receivables(s),
      (q) => q.withholding(s),
      (q) => q.netWorth(s, registers: registers).map((w) => w.valueMinor),
      (q) => q.profit(s),
      (q) => q.cashReceivedFromClients(s),
      (q) => q.stockValue(s),
    ]) {
      final a = read(first);
      final b = read(second);
      expect(b, a);
      expect(b.generation, first.generation);
    }

    // A change to the ledger is a new generation.
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: eat(2026, 11, 20, 10),
            amountMinor: kes(500),
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.till),
            source: TransactionSource.sms,
          ),
        );
    await pumpEventQueue();
    final third = await queries();
    expect(third.generation, greaterThan(first.generation));
    expect(third.spending(s).value, kes(12000 + 500));
  });

  test('a filter picks postings and never changes the basis', () async {
    final q = await queries();
    final whole = q.totals(scope()).value;

    // Picking every account picks the same transactions by the same
    // journal rules: only the interest, on no account, leaves: from
    // financial costs, where loan interest counts (HX-35; was: spending).
    final every = q
        .totals(scope(accounts: AccountScope.ids({mpesa, kcb})))
        .value;
    expect(every.incomeMinor, whole.incomeMinor);
    expect(every.moneyInMinor, whole.moneyInMinor);
    expect(every.feesMinor, whole.feesMinor - kes(1000));
    expect(every.spendingMinor, whole.spendingMinor);
    expect(every.spendingMinor, kes(12000));

    // Picking KCB alone: the move to M-Pesa, not picked, is money out.
    final kcbOnly = q.totals(scope(accounts: AccountScope.ids({kcb}))).value;
    expect(kcbOnly.incomeMinor, kes(50000));
    expect(kcbOnly.spendingMinor + kcbOnly.feesMinor, kes(20000 + 30));

    // A reconciliation filter with nothing to leave out is the accrual
    // figure, interest included: the basis did not change.
    final unconfirmedOut = q
        .totals(scope(recon: ReconFilter.excludeInferred))
        .value;
    expect(unconfirmedOut, whole);
    expect(unconfirmedOut.spendingMinor, kes(12000));
    expect(unconfirmedOut.feesMinor, kes(30 + 1000));

    // The basis is the one choice of rules: on cash, interest no cash
    // paid is not a financial cost (HX-35; was: not spending, 13,000 on
    // accrual).
    expect(q.spending(scope(basis: Basis.cash)).value, kes(12000));
    expect(q.charges(scope(basis: Basis.cash)).value, kes(30));
  });
}
