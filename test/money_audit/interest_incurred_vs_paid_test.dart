// D-40 (owner, 2 Jan 2027): loan interest stays a financial cost, never
// ordinary spending (D-36), and counts once however it was recorded. But
// interest a lender adds to a loan (incurred, capitalised) moves no money:
// the debt and the costs rise, money out does not. When a repayment's
// interest part later pays it, that part first clears the interest already
// added to that loan: it comes off the debt and is interest paid (money
// out), never a second cost. Only interest beyond what was added is a new
// cost. Interest paid by hand stays paid and a cost, counted once.
//
// Synthetic data, worked out by hand. M-Pesa opens with 50,000 on 1 Oct
// 2026. A bank loan of 100,000; the lender's statement of 20 Nov says
// 110,000, so 10,000 of interest is added in November. Repayments from
// M-Pesa in December.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/added_interest_reader.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/categories/default_categories.dart';
import 'package:pesaclarity/src/domain/debts/added_interest.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/domain/wrapped/year_ledger.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';
import 'package:pesaclarity/src/features/home/application/health_index_provider.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';
import 'package:pesaclarity/src/features/insights/application/insights_providers.dart';
import 'package:pesaclarity/src/features/ledger/application/ledger_queries_providers.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late int mpesa;
  late int loan;
  final november = YearMonth(2026, 11);
  final december = YearMonth(2026, 12);

  setUp(() async {
    db = openTestDatabase();
    mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Test M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 10, 1, 0),
            openingBalanceMinor: Value(kes(50000)),
          ),
        );
    loan = await DriftDebtsRepository(db).add(
      DebtsCompanion.insert(
        lender: 'Test bank loan',
        type: DebtType.bankLoan,
        startingBalanceMinor: kes(100000),
        currency: const Value('KES'),
      ),
    );
  });

  tearDown(() => db.close());

  /// The lender's statement of 20 Nov: 110,000, so 10,000 of interest.
  Future<void> addInterest() async {
    final debts = DriftDebtsRepository(db);
    final check = await debts.loanCheck(
      loan,
      lenderBalanceMinor: kes(110000),
      statementDate: CalendarDate(2026, 11, 20),
    );
    expect(check.gapMinor, kes(10000));
    await debts.addInterestAdjustment(
      loan,
      check,
      reason: 'Interest the lender added',
      at: eat(2026, 11, 21, 9),
    );
  }

  /// A repayment of [shillings] from M-Pesa on 10 Dec, [interest] of it
  /// interest (null: nobody said, all principal).
  Future<int> repay(int shillings, {int? interest}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: eat(2026, 12, 10, 10),
          amountMinor: kes(shillings),
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.loanRepayment),
          debtId: Value(loan),
          interestPartMinor: Value(interest == null ? null : kes(interest)),
          source: TransactionSource.manual,
        ),
      );

  ProviderContainer on(DateTime now) {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<T> read<T>(ProviderContainer c, ProviderListenable<Future<T>> p) {
    c.listen(p, (_, _) {});
    return c.read(p);
  }

  /// The query layer's totals for [month], read in late December.
  Future<LedgerTotals> totalsOf(YearMonth month) async {
    final c = on(eat(2026, 12, 28, 7));
    final queries = await read(c, ledgerQueriesProvider.future);
    return queries
        .totals(FinancialScope.month(c.read(activeSpaceIdProvider), month))
        .value;
  }

  Future<int> owed() async =>
      (await DriftDebtsRepository(db).debts(today: CalendarDate(2026, 12, 28)))
          .single
          .balanceMinor;

  Future<int> held() async => (await read(
    on(eat(2026, 12, 28, 7)),
    balancesOverviewProvider.future,
  )).byId(mpesa)!.heldMinor;

  /// Loan interest in the books, all time: the expense counted once.
  Future<int> booksInterest() async {
    final books = await read(on(eat(2026, 12, 28, 7)), booksProvider.future);
    final category = (await (db.select(
      db.categories,
    )..where((c) => c.key.equals(loanInterestCategoryKey))).getSingle()).id;
    return books.balanceOf(
      BookAccount.category(category, income: false),
      currency: 'KES',
    );
  }

  test('(a) interest added with no cash: a cost and debt, never money out, '
      'spending or a balance change', () async {
    await addInterest();
    final t = await totalsOf(november);
    expect(t.spendingMinor, 0);
    expect(t.feesMinor, kes(10000), reason: 'financial costs');
    expect(t.interestIncurredMinor, kes(10000));
    expect(t.capitalisedInterestMinor, kes(10000));
    expect(t.interestPaidMinor, 0);
    expect(t.moneyOutMinor, 0);
    expect(await owed(), kes(110000));
    expect(await held(), kes(50000), reason: 'no account moved');
    expect(await booksInterest(), kes(10000));

    // Home, read in November, agrees.
    final home = await read(
      on(eat(2026, 11, 28, 7)),
      homePeriodViewProvider(HomePeriod.thisMonth).future,
    );
    expect(home.sums.outMinor, 0);
  });

  test(
    '(b) interest added, then paid by a repayment split as interest: '
    'one cost, debt back, paid and money out in the payment month only',
    () async {
      // The repayment is recorded first and the statement entered after, as
      // happens: the journal is read in between, so the interest added later
      // must still be cleared by it.
      await repay(10000, interest: 10000);
      await JournalRepository(db).sync();
      await addInterest();

      final nov = await totalsOf(november);
      final dec = await totalsOf(december);
      expect(nov.feesMinor, kes(10000));
      expect(nov.moneyOutMinor, 0);
      expect(dec.feesMinor, 0, reason: 'no second cost');
      expect(dec.interestIncurredMinor, 0);
      expect(dec.interestPaidMinor, kes(10000));
      expect(dec.capitalisedInterestPaidMinor, kes(10000));
      expect(dec.moneyOutMinor, kes(10000));
      expect(dec.spendingMinor, 0);
      expect(dec.debtRepaymentMinor, 0, reason: 'no principal');
      expect(await owed(), kes(100000));
      expect(await held(), kes(40000));
      expect(await booksInterest(), kes(10000), reason: 'counted once');

      // Recomputed from scratch, nothing counts twice.
      await JournalRepository(db).rebuild();
      await JournalRepository(db).sync();
      expect(await totalsOf(december), dec);
      expect(await booksInterest(), kes(10000));
      expect(await owed(), kes(100000));
    },
  );

  test('(c) a repayment of 15,000 with 12,000 interest: 10,000 clears the '
      'interest added, 2,000 is a new cost, 3,000 principal', () async {
    await addInterest();
    await repay(15000, interest: 12000);
    final dec = await totalsOf(december);
    expect(dec.interestIncurredMinor, kes(2000));
    expect(dec.feesMinor, kes(2000));
    expect(dec.capitalisedInterestPaidMinor, kes(10000));
    expect(dec.interestPaidMinor, kes(12000));
    expect(dec.debtRepaymentMinor, kes(3000));
    expect(dec.moneyOutMinor, kes(12000));
    expect(await owed(), kes(110000 - 3000 - 10000));
    expect(await booksInterest(), kes(12000));

    final cleared = (await readAddedInterest(db)).cleared;
    expect(clearedByTransaction(cleared).values.single, kes(10000));

    // Totals by category (Insights' costs card, Plan) agree: the interest
    // added in November, the new 2,000 in December.
    final c = on(eat(2026, 12, 28, 7));
    final insights = (await read(c, insightsSummaryProvider.future)).current;
    expect(insights.month, december);
    expect(insights.leakage.loanInterestMinor, kes(2000));
    final entries = await DriftTransactionsRepository(db)
        .categoryEntries(from: december.startInstant, to: december.endInstant);
    final byCategory = LedgerTotals.of(
      entries,
      from: december.startInstant,
      to: december.endInstant,
    );
    expect(byCategory.loanInterestMinor, kes(2000));
    expect(byCategory.capitalisedInterestPaidMinor, kes(10000));
    expect(byCategory.debtRepaymentMinor, kes(3000));
    expect(byCategory.moneyOutMinor, kes(12000));
  });

  test(
    '(d) interest added, then a repayment nobody split: all principal; '
    'the interest added stays capitalised in the debt, a cost once',
    () async {
      await addInterest();
      await repay(10000);
      final nov = await totalsOf(november);
      final dec = await totalsOf(december);
      expect(nov.feesMinor + dec.feesMinor, kes(10000));
      expect(dec.interestPaidMinor, 0);
      expect(dec.debtRepaymentMinor, kes(10000));
      expect(dec.moneyOutMinor, 0, reason: 'principal is never money out');
      expect(await owed(), kes(100000));
      final read = await readAddedInterest(db);
      expect(read.cleared, isEmpty);
      expect(
        capitalisedInterestOutstanding(
          added: read.added,
          cleared: read.cleared,
        )[loan],
        kes(10000),
      );
    },
  );

  test(
    '(e) interest paid by hand counts once on Insights\' costs card',
    () async {
      await DriftDebtsRepository(db).recordPayment(
        loan,
        eat(2026, 12, 12, 9),
        kes(3000),
        interestMinor: kes(500),
      );
      final c = on(eat(2026, 12, 28, 7));
      final insights = (await read(c, insightsSummaryProvider.future)).current;
      expect(insights.leakage.loanInterestMinor, kes(500));
      expect(insights.totals.loanInterestMinor, kes(500));
      expect(insights.totals.interestPaidMinor, kes(500));
    },
  );

  test('(f) Home, Insights, Health and the year agree', () async {
    await addInterest();
    await repay(15000, interest: 12000);
    final moneyOut = kes(12000);
    final costs = kes(2000);

    final c = on(eat(2026, 12, 28, 7));
    final home = await read(
      c,
      homePeriodViewProvider(HomePeriod.thisMonth).future,
    );
    final lastMonth = await read(
      c,
      homePeriodViewProvider(HomePeriod.lastMonth).future,
    );
    final insights = (await read(c, insightsSummaryProvider.future)).current;
    final window = await read(c, insightsWindowTotalsProvider.future);
    final queries = await read(c, ledgerQueriesProvider.future);
    final year = YearLedger.read(
      queries,
      await DriftTransactionsRepository(db)
          .ledgerEntries(from: DateTime.utc(2026), to: DateTime.utc(2027)),
      spaceId: c.read(activeSpaceIdProvider),
      from: CalendarDate(2026, 1, 1),
      to: CalendarDate(2027, 1, 1),
    );

    expect(home.sums.outMinor, moneyOut);
    expect(lastMonth.sums.outMinor, 0);
    expect(insights.spendingMinor, moneyOut);
    expect(insights.totals.feesMinor, costs);
    expect(window.moneyOutMinor, moneyOut);
    expect(year.months[december]!.moneyOutMinor, moneyOut);
    expect(year.months[november]!.moneyOutMinor, 0);
    expect(year.moneyOutMinor, moneyOut);
    expect(year.financialCostsMinor, kes(10000) + costs);
    expect(year.interestMinor, kes(12000), reason: 'incurred, once');
    expect(year.totals.interestPaidMinor, kes(12000));

    // Health scores the last full month: read on 5 January, December.
    final january = on(eat(2027, 1, 5, 7));
    final health = (await read(january, healthIndexProvider.future))!;
    expect(health.index.month, december);
    expect(health.index.inputs.spendingMinor, moneyOut);
  });
}
