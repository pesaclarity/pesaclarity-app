import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/books/application/books_providers.dart';
import 'package:pesaclarity/src/features/goals/application/goals_overview_provider.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';
import 'package:pesaclarity/src/features/insights/application/insights_providers.dart';
import 'package:pesaclarity/src/features/plan/application/plan_providers.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

/// A made-up November seeded into the database, read through the
/// providers behind Home, Accounts, Activity, Plan, Insights and Books.
/// Where two screens measure the same thing over the same month they must
/// agree to the shilling. Intended differences, checked below:
/// - Money in (Home, Insights) counts the 700 from someone not yet named;
///   income (Insights, Books) does not until it is named.
/// - Plan's actuals count savings moved by category and leave fees out;
///   Home, Insights and Books count fees as money out / expenses.
/// - Accounts' total leaves savings accounts out (as On hand does); net
///   worth counts them.
void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late int mpesa;
  late int kcb;
  late int mshwari;
  final now = eat(2026, 11, 28);
  final month = YearMonth(2026, 11);

  setUp(() async {
    db = openTestDatabase();
    Future<int> account(String name, AccountType type, int opening) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: type,
            openingDate: eat(2026, 11, 1, 0),
            openingBalanceMinor: Value(opening),
          ),
        );
    mpesa = await account('Test M-Pesa', AccountType.mpesa, kes(2000));
    kcb = await account('Test KCB', AccountType.bank, kes(10000));
    mshwari = await account('Test M-Shwari', AccountType.sacco, 0);

    Future<int> category(
      String name,
      CategoryType type, {
      bool daily = false,
    }) => db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: name,
            type: type,
            isDailySpending: Value(daily),
          ),
        );
    final salary = await category('Test salary', CategoryType.income);
    final food = await category('Test food', CategoryType.expense, daily: true);
    final power = await category('Test power', CategoryType.expense);
    final gifts = await category('Test gifts', CategoryType.expense);
    final savings = await category('Test savings', CategoryType.savings);

    Future<int> add(
      int account,
      int day,
      int amount,
      TransactionDirection direction,
      TransactionKind kind, {
      int fee = 0,
      int? categoryId,
      TransactionSource source = TransactionSource.manual,
      int? owedAfter,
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
            categoryOverrideId: Value(categoryId),
            source: source,
            owedAfterMinor: Value(owedAfter),
          ),
        );
    Future<void> pair(int a, int b) async {
      await (db.update(db.transactions)..where((t) => t.id.equals(a))).write(
        TransactionsCompanion(transferPairId: Value(b)),
      );
      await (db.update(db.transactions)..where((t) => t.id.equals(b))).write(
        TransactionsCompanion(transferPairId: Value(a)),
      );
    }

    const out = TransactionDirection.outflow;
    const inn = TransactionDirection.inflow;
    // Salary 50,000 into KCB.
    await add(
      kcb,
      2,
      kes(50000),
      inn,
      TransactionKind.bank,
      categoryId: salary,
    );
    // KCB sends M-Pesa 20,000, fee 30: an own transfer.
    await pair(
      await add(kcb, 3, kes(20000), out, TransactionKind.bank, fee: kes(30)),
      await add(mpesa, 3, kes(20000), inn, TransactionKind.received),
    );
    // Paybill for power 1,000, fee 23.
    await add(
      mpesa,
      5,
      kes(1000),
      out,
      TransactionKind.paybill,
      fee: kes(23),
      categoryId: power,
    );
    // Fuliza: 300 drawn, 303 paid back (3 is its fee). The draw's message
    // prints its 3 access fee and 303 owed: the evidence the 3 was a
    // charge (D2, D8: a charge only from what a message says, never from
    // an unverified price list).
    await add(
      mpesa,
      6,
      kes(300),
      inn,
      TransactionKind.fulizaDraw,
      fee: kes(3),
      source: TransactionSource.sms,
      owedAfter: kes(303),
    );
    // Its repayment's message says nothing is left.
    await add(
      mpesa,
      7,
      kes(303),
      out,
      TransactionKind.fulizaRepayment,
      source: TransactionSource.sms,
      owedAfter: 0,
    );
    // Food at a till 800; a gift sent to a friend 1,500.
    await add(mpesa, 8, kes(800), out, TransactionKind.till, categoryId: food);
    await add(
      mpesa,
      8,
      kes(1500),
      out,
      TransactionKind.sent,
      categoryId: gifts,
    );
    // 700 from someone not yet named: money in, not yet income.
    await add(mpesa, 9, kes(700), inn, TransactionKind.received);
    // 5,000 moved into M-Shwari savings.
    await pair(
      await add(
        mpesa,
        10,
        kes(5000),
        out,
        TransactionKind.sent,
        categoryId: savings,
      ),
      await add(mshwari, 10, kes(5000), inn, TransactionKind.received),
    );
    // 200 of the food given back.
    await add(
      mpesa,
      12,
      kes(200),
      inn,
      TransactionKind.reversal,
      categoryId: food,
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

  test('every screen agrees on the month', () async {
    // Worked out by hand.
    final income = kes(50000);
    final moneyIn = income + kes(700);
    final spending = kes(1000 + 800 + 1500) - kes(200);
    final fees = kes(30 + 23 + 3);
    final mpesaHeld =
        kes(2000 + 20000 - 1000 - 23 + 300 - 303 - 800 - 1500 + 700 - 5000) +
        kes(200);
    final kcbHeld = kes(10000 + 50000 - 20000 - 30);
    final mshwariHeld = kes(5000);
    final opening = kes(2000 + 10000);

    // Home: this month's money in and out.
    final home = await read(
      homePeriodViewProvider(HomePeriod.thisMonth).future,
    );
    // Insights: the month's totals.
    final insights = (await read(insightsSummaryProvider.future)).current;
    // Plan: what each category got this month.
    final plan = await read(planViewProvider(month).future);
    // Books: the journal for the month.
    final books = await read(booksProvider.future);
    // Accounts: each account's balance.
    final overview = await read(balancesOverviewProvider.future);
    // Goals: net worth.
    final goals = await read(goalsOverviewProvider.future);

    // Home and Insights: same rules, same month.
    expect(home.sums.inMinor, moneyIn);
    expect(home.sums.outMinor, spending + fees);
    expect(home.sums.feesMinor, fees);
    expect(insights.totals.incomeMinor, income);
    expect(insights.totals.moneyInMinor, moneyIn);
    expect(insights.spendingMinor, spending + fees);
    expect(insights.totals.feesMinor, fees);

    // Activity: Home's days are Activity's day groups, with the same
    // rules for each day's in and out.
    var dayIn = 0;
    var dayOut = 0;
    for (final d in home.days) {
      dayIn += d.sums.inMinor;
      dayOut += d.sums.outMinor;
    }
    // Home lists its last three days with records, as Activity groups
    // them: the 12th (200 of food given back), the 10th (only the move to
    // M-Shwari, neither in nor out) and the 9th (700 in).
    expect(home.days.map((d) => d.date.day), [12, 10, 9]);
    expect(dayIn, kes(700));
    expect(dayOut, -kes(200));

    // Plan: spending by category plus savings, never fees (intended:
    // Plan tracks what each category got; fees show on Home and
    // Insights).
    expect(plan.review.actualMinor, spending + kes(5000));

    // Books: income and expenses for the month match the totals. The
    // 700 from someone not named sits in a liability until named, so it
    // is money in but not income in either place.
    final from = month.startInstant;
    final to = month.endInstant;
    expect(
      books.totalOf(
        BookAccountClass.income,
        currency: 'KES',
        from: from,
        to: to,
      ),
      income,
    );
    expect(
      books.totalOf(
        BookAccountClass.expense,
        currency: 'KES',
        from: from,
        to: to,
      ),
      spending + fees,
    );

    // Accounts: balances by hand.
    expect(overview.byId(mpesa)!.heldMinor, mpesaHeld);
    expect(overview.byId(kcb)!.heldMinor, kcbHeld);
    expect(overview.byId(mshwari)!.heldMinor, mshwariHeld);
    // Accounts' total leaves savings out, as On hand does.
    expect(overview.totalMinor('KES'), mpesaHeld + kcbHeld);

    // Net worth: every balance, nothing owed (Fuliza repaid), and it rose
    // by money in less money out since the month began.
    expect(goals.netWorth.valueMinor, mpesaHeld + kcbHeld + mshwariHeld);
    expect(goals.netWorth.valueMinor, opening + moneyIn - spending - fees);
  });
}
