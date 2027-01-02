// DB-22, DB-16: Health reads the month as Plan and Home do, from the query
// layer. Figures worked out by hand. Synthetic data only.
//
// September 2026, read on Monday 26 October (September is the last full
// month). Salary of 50,000 comes in on 1 September. On 10 September one
// payment of 30,000 pays rent and water: split into Rent 25,000 and
// Utilities 5,000. September's plan gives Rent 25,000.
//
// - Plan adherence: Rent's actual is its part, 25,000, within its 25,000,
//   so 1 of 1 planned categories is within budget. Read as the whole
//   payment, Rent would be 30,000 and over.
// - A lender's statement on 20 September says 2,000 of interest was added
//   that the app had not recorded. It moved no money (D-40), so Home's
//   September money out leaves it out, and Health's spending agrees:
//   30,000 (was 30,000 + 2,000 = 32,000).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/data/repositories/split_repository.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart' as inputs;
import 'package:pesaclarity/src/domain/split/split_payment.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/home/application/health_index_provider.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';

import '../../domain/fixtures.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  final september = YearMonth(2026, 9);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => eat(2026, 10, 26, 8)),
      ],
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<int> category(String key) async => (await (db.select(
    db.categories,
  )..where((c) => c.key.equals(key))).getSingle()).id;

  Future<void> seed({bool interest = false}) async {
    final mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Test M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026),
            openingBalanceMinor: Value(kes(100000)),
          ),
        );
    final rent = await category('rent');
    final utilities = await category('utilities');
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: eat(2026, 9, 1),
            amountMinor: kes(50000),
            direction: TransactionDirection.inflow,
            categoryOverrideId: Value(await category('salary')),
            source: TransactionSource.manual,
          ),
        );
    final paid = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: eat(2026, 9, 10),
            amountMinor: kes(30000),
            direction: TransactionDirection.outflow,
            categoryOverrideId: Value(rent),
            source: TransactionSource.manual,
          ),
        );
    await SplitRepository(db).saveSplit(paid, [
      TransactionPart(amountMinor: kes(25000), categoryId: rent),
      TransactionPart(amountMinor: kes(5000), categoryId: utilities),
    ]);
    await DriftPlanRepository(db).saveBudgetItem(
      inputs.BudgetItem(
        month: september,
        name: 'Rent',
        categoryId: rent,
        amountMinor: kes(25000),
        kind: BudgetItemKind.oneOff,
      ),
    );
    if (!interest) return;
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
        lenderBalanceMinor: kes(102000),
        statementDate: CalendarDate(2026, 9, 20),
      ),
      reason: 'Interest the app had not recorded',
      at: eat(2026, 9, 20),
    );
  }

  test('a split payment counts by its parts against the plan', () async {
    await seed();
    final health = (await container.read(healthIndexProvider.future))!;
    expect(health.index.month, september);
    expect(health.index.inputs.incomeMinor, kes(50000));
    expect(health.index.inputs.spendingMinor, kes(30000));
    expect(health.index.inputs.plannedCategories, 1);
    expect(health.index.inputs.categoriesWithinBudget, 1);
  });

  test('interest a lender added counts as Home counts it', () async {
    await seed(interest: true);
    final health = (await container.read(healthIndexProvider.future))!;
    // D-40 rule change: was kes(32000) (accrued interest counted as money
    // out).
    expect(health.index.inputs.spendingMinor, kes(30000));
    final home = await container.read(
      homePeriodViewProvider(HomePeriod.lastMonth).future,
    );
    // D-40 rule change: was kes(32000) (accrued interest counted as money
    // out).
    expect(home.sums.outMinor, kes(30000));
  });
}
