// Lineage L1 (personal): two pages show different figures after one write,
// because a money input reaches one provider and not the other.
//
// 1. safeToSpendTodayProvider reads the rainy day fund with `ref.read`
//    (lib/src/features/home/application/safe_to_spend_provider.dart:84), and
//    the fund lives in app_settings, which is not among the tables
//    `ledgerTableUpdates` watches (transactions_repository.dart:1509-1551).
//    onHandProvider and untilNextMoneyProvider `watch` it. After a move into
//    the fund, On hand drops and Safe to spend keeps the old On hand.
// 2. debt_interest_adjustments is not among the watched tables, and
//    saveInterestAdjustment (ledger_controls_actions.dart:68-83) invalidates
//    only loansToCheckProvider. Net worth on Goals and the Debts screen keep
//    the old debt while the repository already holds the new balance.
//
// Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/debts/application/debts_overview_provider.dart';
import 'package:pesaclarity/src/features/goals/application/goals_overview_provider.dart';
import 'package:pesaclarity/src/features/home/application/safe_to_spend_provider.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';

import '../test/helpers/test_app.dart';

/// Lets the database's change notices reach the providers.
Future<void> _settle() async {
  for (var i = 0; i < 10; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());

  test('after a move into the rainy day fund, Safe to spend uses the same On '
      'hand as Home', () async {
    final food = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Example food',
            type: CategoryType.expense,
            isDailySpending: const Value(true),
          ),
        );
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026),
            openingBalanceMinor: const Value(2000000),
          ),
        );
    await db
        .into(db.recurring)
        .insert(
          RecurringCompanion.insert(
            name: 'Food',
            categoryId: Value(food),
            amountMinor: 2500000,
            frequency: RecurrenceFrequency.monthly,
            startDate: DateTime.utc(2026),
          ),
        );
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        // Monday 26 October 2026, 08:00 EAT.
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 26, 5)),
      ],
    );
    addTearDown(c.dispose);
    c
      ..listen(onHandProvider, (_, _) {})
      ..listen(safeToSpendTodayProvider, (_, _) {});
    final onHandBefore = (await c.read(onHandProvider.future))!.totalMinor;
    final safeBefore = (await c.read(safeToSpendTodayProvider.future))!;
    expect(onHandBefore, 2000000);
    expect(safeBefore.onHandMinor, onHandBefore);

    // 5,000 goes into the rainy day fund (Home's "Put money aside").
    await c.read(rainyDayFundProvider.notifier).move(500000);
    await _settle();

    final onHandAfter = (await c.read(onHandProvider.future))!.totalMinor;
    final safeAfter = (await c.read(safeToSpendTodayProvider.future))!;
    expect(onHandAfter, 1500000, reason: 'Home On hand follows the fund');
    expect(
      safeAfter.onHandMinor,
      onHandAfter,
      reason:
          'Safe to spend still caps at On hand ${safeAfter.onHandMinor! / 100} '
          'while Home shows ${onHandAfter / 100}',
    );
  });

  test('after an interest adjustment, Goals net worth and Debts show the debt '
      'the repository holds', () async {
    final debts = DriftDebtsRepository(db);
    final loan = await debts.add(
      DebtsCompanion.insert(
        lender: 'Example bank loan',
        type: DebtType.bankLoan,
        startingBalanceMinor: 10000000,
        currency: const Value('KES'),
      ),
    );
    final today = CalendarDate(2026, 12, 14);
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 14, 7)),
      ],
    );
    addTearDown(c.dispose);
    c
      ..listen(goalsOverviewProvider, (_, _) {})
      ..listen(debtsOverviewProvider, (_, _) {});
    expect(
      (await c.read(goalsOverviewProvider.future)).netWorth.debtsMinor,
      10000000,
    );

    // The lender's statement says 110,000: the person adds the 10,000
    // interest the app had not recorded (Debts › Check against lender).
    final check = await debts.loanCheck(
      loan,
      lenderBalanceMinor: 11000000,
      statementDate: CalendarDate(2026, 11, 30),
    );
    await debts.addInterestAdjustment(
      loan,
      check,
      reason: 'Interest the app had not recorded',
      at: DateTime.utc(2026, 12, 1, 9),
    );
    await _settle();

    final held = (await debts.debts(today: today)).single.balanceMinor;
    expect(held, 11000000, reason: 'the repository has the new balance');
    final goals = await c.read(goalsOverviewProvider.future);
    expect(
      goals.netWorth.debtsMinor,
      held,
      reason:
          'Goals net worth still subtracts '
          '${goals.netWorth.debtsMinor / 100} of debt',
    );
    final overview = await c.read(debtsOverviewProvider.future);
    expect(overview.debts.single.balanceMinor, held);
  });
}
