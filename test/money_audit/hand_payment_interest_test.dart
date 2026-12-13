import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/categories/default_categories.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';
import 'package:pesaclarity/src/features/insights/application/insights_providers.dart';
import 'package:pesaclarity/src/features/plan/application/plan_providers.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

/// Interest in a loan payment recorded by hand counts as Loan interest
/// spending, as the interest in a repayment read from a message does, and
/// only the principal comes off what is owed. A hand payment moves no
/// account, so no balance changes. Made-up lender and amounts, worked out
/// by hand.
void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late int mpesa;
  late int debt;
  late int loanInterest;
  final now = eat(2026, 11, 28);
  final month = YearMonth(2026, 11);

  setUp(() async {
    db = openTestDatabase();
    mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Test M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 11, 1, 0),
            openingBalanceMinor: Value(kes(20000)),
          ),
        );
    debt = await db
        .into(db.debts)
        .insert(
          DebtsCompanion.insert(
            lender: 'Test Bank',
            type: DebtType.bankLoan,
            startingBalanceMinor: kes(100000),
            annualRateBasisPoints: const Value(1200),
          ),
        );
    loanInterest = (await (db.select(
      db.categories,
    )..where((c) => c.key.equals(loanInterestCategoryKey))).getSingle()).id;
    final food = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Test food',
            type: CategoryType.expense,
          ),
        );
    // Food 800 at a till.
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: eat(2026, 11, 4, 10),
            amountMinor: kes(800),
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.till),
            categoryOverrideId: Value(food),
            source: TransactionSource.manual,
          ),
        );
    // A repayment from a message: 5,000, of it 1,000 interest.
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: eat(2026, 11, 5, 10),
            amountMinor: kes(5000),
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.loanRepayment),
            debtId: Value(debt),
            interestPartMinor: Value(kes(1000)),
            source: TransactionSource.manual,
          ),
        );
    // Paid by hand: 3,000, of it 500 interest.
    await DriftDebtsRepository(db).recordPayment(
      debt,
      eat(2026, 11, 12, 9),
      kes(3000),
      interestMinor: kes(500),
    );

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

  Future<T> read<T>(ProviderListenable<Future<T>> p) async {
    container.listen(p, (_, _) {});
    return container.read(p);
  }

  test('every screen counts it once, under Loan interest', () async {
    final interest = kes(1000 + 500);
    final spending = kes(800) + interest;

    final home = await read(
      homePeriodViewProvider(HomePeriod.thisMonth).future,
    );
    final insights = (await read(insightsSummaryProvider.future)).current;
    final plan = await read(planViewProvider(month).future);
    final books = await read(booksProvider.future);
    final overview = await read(balancesOverviewProvider.future);

    // Dashboard, reports and budget agree.
    expect(home.sums.outMinor, spending);
    expect(insights.spendingMinor, spending);
    expect(plan.review.actualMinor, spending);
    expect(
      plan.review.categories
          .singleWhere((c) => c.categoryId == loanInterest)
          .actualMinor,
      interest,
    );
    expect(
      books.totalOf(
        BookAccountClass.expense,
        currency: 'KES',
        from: month.startInstant,
        to: month.endInstant,
      ),
      spending,
    );

    // Only principal comes off what is owed: 100,000 - 4,000 - 2,500.
    final owed = (await DriftDebtsRepository(
      db,
    ).debts(today: CalendarDate(2026, 11, 28))).single.balanceMinor;
    expect(owed, kes(100000 - 4000 - 2500));

    // A hand payment moves no account, and is never an Activity line.
    expect(overview.byId(mpesa)!.heldMinor, kes(20000 - 800 - 5000));
    for (final day in home.days) {
      expect(day.date, isNot(CalendarDate(2026, 11, 12)));
    }
  });

  test('read once by totals, never as a transaction', () async {
    final repo = DriftTransactionsRepository(db);
    final from = month.startInstant;
    final to = month.endInstant;
    final ledger = await repo.ledgerEntries(from: from, to: to);
    expect(ledger.where((e) => e.isHandPaymentInterest), isEmpty);

    final byCategory = await repo.categoryEntries(from: from, to: to);
    final hand = byCategory.where((e) => e.isHandPaymentInterest).toList();
    expect(hand, hasLength(1));
    expect(hand.single.amountMinor, kes(500));
    expect(hand.single.categoryId, loanInterest);
    // Oldest first, among the rest.
    expect(
      byCategory.map((e) => e.occurredAt).toList(),
      [...byCategory.map((e) => e.occurredAt)]..sort(),
    );

    // On no account: a view of one account leaves it out.
    expect(
      (await repo.categoryEntries(
        from: from,
        to: to,
        accountIds: {mpesa},
      )).where((e) => e.isHandPaymentInterest),
      isEmpty,
    );
  });

  test('cleared interest stops counting; a payment of no interest never '
      'counts', () async {
    final payment = (await db.select(db.loanPayments).getSingle()).id;
    await DriftDebtsRepository(db).setHandPaymentInterest(payment, null);
    final entries = await DriftTransactionsRepository(db)
        .categoryEntries(from: month.startInstant, to: month.endInstant);
    expect(entries.where((e) => e.isHandPaymentInterest), isEmpty);
    final insights = (await read(insightsSummaryProvider.future)).current;
    expect(insights.spendingMinor, kes(800 + 1000));
  });
}
