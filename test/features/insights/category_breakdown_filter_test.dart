// DB-9, L1-1: the breakdown a slice opens follows the whole Insights filter
// (time, accounts and money out or in), so the slice tapped and the
// breakdown agree. Synthetic data; figures by hand.
//
// December 2026, Personal. Food has a subcategory, Lunch; Business (income)
// has a subcategory, Stall.
// - M-Pesa: Lunch 3,000 on 5 Dec; Stall 7,000 in on 8 Dec.
// - KCB: Food 2,000 on 6 Dec.
// M-Pesa only, money out: Food 3,000 (all Lunch). All accounts: 5,000.
// M-Pesa only, money in: Food nothing; Business 7,000 (all Stall).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/insights/insights_filter.dart';
import 'package:pesaclarity/src/domain/insights/spending_charts.dart';
import 'package:pesaclarity/src/features/insights/application/insights_providers.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 20, 7);

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late int mpesa;
  late int bank;
  late int food;
  late int lunch;
  late int business;
  late int stall;

  setUp(() async {
    db = openTestDatabase();
    Future<int> account(String name, AccountType type) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: type,
            openingDate: DateTime.utc(2026, 10),
            openingBalanceMinor: Value(kes(50000)),
          ),
        );
    Future<int> category(String name, CategoryType type, {int? parent}) => db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: name,
            type: type,
            parentId: Value(parent),
          ),
        );
    mpesa = await account('M-Pesa', AccountType.mpesa);
    bank = await account('KCB', AccountType.bank);
    food = await category('Example food', CategoryType.expense);
    lunch = await category('Example lunch', CategoryType.expense, parent: food);
    business = await category('Example business', CategoryType.income);
    stall = await category(
      'Example stall',
      CategoryType.income,
      parent: business,
    );
    Future<void> add(
      int accountId,
      DateTime at,
      int shillings,
      int categoryId, {
      bool out = true,
    }) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: accountId,
            occurredAt: at,
            amountMinor: kes(shillings),
            direction: out
                ? TransactionDirection.outflow
                : TransactionDirection.inflow,
            kind: Value(out ? TransactionKind.till : TransactionKind.bank),
            source: TransactionSource.sms,
            categoryOverrideId: Value(categoryId),
          ),
        );
    await add(mpesa, DateTime.utc(2026, 12, 5, 9), 3000, lunch);
    await add(mpesa, DateTime.utc(2026, 12, 8, 9), 7000, stall, out: false);
    await add(bank, DateTime.utc(2026, 12, 6, 9), 2000, food);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
    addTearDown(container.dispose);
  });
  tearDown(() => db.close());

  Future<int> breakdownTotal(int categoryId, InsightsFilter filter) async {
    final provider = categoryBreakdownProvider((categoryId, filter));
    container.listen(provider, (_, _) {});
    return (await container.read(provider.future)).totalMinor;
  }

  Future<int> slice(SliceKey key) async {
    container.listen(spendingChartProvider, (_, _) {});
    final chart = await container.read(spendingChartProvider.future);
    return chart.slices.where((s) => s.key == key).firstOrNull?.amountMinor ??
        0;
  }

  test(
    'M-Pesa picked: the Food slice and its breakdown both show 3,000',
    () async {
      container.read(insightsFilterProvider.notifier).setAccounts({mpesa});
      final filter = container.read(insightsFilterProvider);
      expect(await slice(CategorySlice(food)), kes(3000));
      expect(await breakdownTotal(food, filter), kes(3000));
      expect(
        await breakdownTotal(food, const InsightsFilter()),
        kes(5000),
        reason: 'all accounts',
      );
    },
  );

  test(
    'money in picked: the breakdown shows money in, never spending',
    () async {
      container.read(insightsFilterProvider.notifier)
        ..setAccounts({mpesa})
        ..setFlow(MoneyFlow.moneyIn);
      final filter = container.read(insightsFilterProvider);
      expect(await slice(CategorySlice(business)), kes(7000));
      expect(await breakdownTotal(business, filter), kes(7000));
      expect(await breakdownTotal(food, filter), 0);
      final provider = categoryBreakdownProvider((business, filter));
      final rows = (await container.read(provider.future)).rows;
      expect(rows.single.subcategoryId, stall);
    },
  );
}
