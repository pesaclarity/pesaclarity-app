// Your year against Home, Insights and the shared query layer, through the
// app's own providers over in-memory databases: Personal and two
// businesses, each in its own database, as on a phone. For the same space,
// currency and days the figures agree to the shilling, no space's money is
// counted in another, and a business-only person gets their business's
// story. Figures worked out by hand. Synthetic data only.
//
// Personal (M-Pesa, opened with 2,000 on 1 Oct 2026):
// - 2 Nov: salary 50,000, filed as Salary.
// - 4 Nov: rent 12,000 by paybill, fee 50, filed as Rent.
// - 5 Nov: 5,000 into M-Shwari, filed as Savings.
// - 6 Nov: Fuliza draws 300; 7 Nov: 300 paid back, nothing owed.
// - 8 Nov: food 800 at a till, filed as Food.
// Money received 50,000. Money out: 12,000 + 800 spending and the 50 fee,
// 12,850. Net cash flow 50,000 - 12,850 = 37,150. Saved 5,000: savings
// rate 5,000 / 50,000 = 10%. Borrowed 300, repaid 300. Financial costs 50.
//
// Sample Shop (a merchant):
// - 10 Nov: sales 30,000, filed as Sales; 12 Nov: stock 18,000, fee 20.
// Revenue 30,000; costs 18,000 + 20 = 18,020; profit 11,980.
//
// Sample Studio (a consultant):
// - 15 Nov: a client pays 40,000, filed as Fees earned; 20 Nov: software
//   2,000. Revenue 40,000; costs 2,000; profit 38,000.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/database/space_databases.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';
import 'package:pesaclarity/src/features/insights/application/insights_providers.dart';
import 'package:pesaclarity/src/features/ledger/application/ledger_queries_providers.dart';
import 'package:pesaclarity/src/features/wrapped/application/wrapped_providers.dart';

import '../../domain/fixtures.dart';
import '../../helpers/spaces_harness.dart';
import '../../helpers/test_app.dart';

const _shop = Space(id: 'shop', name: 'Sample Shop', kind: SpaceKind.business);
const _studio = Space(
  id: 'studio',
  name: 'Sample Studio',
  kind: SpaceKind.business,
);

/// Every space in its own in-memory database.
class _Spaces extends SpaceDatabases {
  _Spaces(super.ref, this.byId);

  final Map<String, AppDatabase> byId;
  final unreadable = <String>{};

  @override
  Future<(AppDatabase, bool)> open(String spaceId) async {
    if (unreadable.contains(spaceId)) throw StateError('$spaceId is busy');
    return (byId[spaceId]!, false);
  }
}

Future<void> _add(
  AppDatabase db,
  int day,
  int shillings, {
  required TransactionDirection direction,
  required TransactionKind kind,
  int fee = 0,
  int? category,
  int? owedAfter,
}) async {
  final account =
      (await db.select(db.accounts).get()).firstOrNull?.id ??
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Test M-Pesa',
              type: AccountType.mpesa,
              openingDate: eat(2026, 10, 1, 0),
              openingBalanceMinor: Value(kes(2000)),
            ),
          );
  await db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: eat(2026, 11, day, 10),
          amountMinor: kes(shillings),
          direction: direction,
          kind: Value(kind),
          feeMinor: Value(kes(fee)),
          categoryOverrideId: Value(category),
          source: TransactionSource.sms,
          owedAfterMinor: Value(owedAfter),
        ),
      );
}

/// A category of the test's own, named apart from the app's defaults.
Future<int> _category(AppDatabase db, String name, CategoryType type) => db
    .into(db.categories)
    .insert(CategoriesCompanion.insert(name: 'Test $name', type: type));

const _in = TransactionDirection.inflow;
const _out = TransactionDirection.outflow;

void main() {
  final now = eat(2026, 11, 28, 7);
  late AppDatabase personal;
  late AppDatabase shop;
  late AppDatabase studio;

  setUp(() async {
    personal = openTestDatabase();
    shop = openTestDatabase();
    studio = openTestDatabase();
    await DriftAppSettingsRepository(
      personal,
    ).writeJson(spacesListKey, spacesToJson([Space.personal, _shop, _studio]));
  });

  tearDown(() async {
    for (final db in [personal, shop, studio]) {
      await db.close();
    }
  });

  Future<void> seedPersonal() async {
    final salary = await _category(personal, 'Salary', CategoryType.income);
    final rent = await _category(personal, 'Rent', CategoryType.expense);
    final food = await _category(personal, 'Food', CategoryType.expense);
    final savings = await _category(personal, 'Savings', CategoryType.savings);
    await _add(
      personal,
      2,
      50000,
      direction: _in,
      kind: TransactionKind.received,
      category: salary,
    );
    await _add(
      personal,
      4,
      12000,
      direction: _out,
      kind: TransactionKind.paybill,
      fee: 50,
      category: rent,
    );
    await _add(
      personal,
      5,
      5000,
      direction: _out,
      kind: TransactionKind.paybill,
      category: savings,
    );
    await _add(
      personal,
      6,
      300,
      direction: _in,
      kind: TransactionKind.fulizaDraw,
    );
    await _add(
      personal,
      7,
      300,
      direction: _out,
      kind: TransactionKind.fulizaRepayment,
      owedAfter: 0,
    );
    await _add(
      personal,
      8,
      800,
      direction: _out,
      kind: TransactionKind.till,
      category: food,
    );
  }

  Future<void> seedBusinesses() async {
    final sales = await _category(shop, 'Sales', CategoryType.income);
    final stock = await _category(shop, 'Stock', CategoryType.expense);
    await _add(
      shop,
      10,
      30000,
      direction: _in,
      kind: TransactionKind.received,
      category: sales,
    );
    await _add(
      shop,
      12,
      18000,
      direction: _out,
      kind: TransactionKind.paybill,
      fee: 20,
      category: stock,
    );
    final fees = await _category(studio, 'Fees earned', CategoryType.income);
    final tools = await _category(studio, 'Software', CategoryType.expense);
    await _add(
      studio,
      15,
      40000,
      direction: _in,
      kind: TransactionKind.received,
      category: fees,
    );
    await _add(
      studio,
      20,
      2000,
      direction: _out,
      kind: TransactionKind.paybill,
      category: tools,
    );
  }

  (ProviderContainer, _Spaces) container() {
    late _Spaces spaces;
    final c = ProviderContainer(
      overrides: [
        activeSpaceIdProvider.overrideWith(ActiveSpaceId.new),
        activeSpaceStoreProvider.overrideWithValue(const NoActiveSpaceStore()),
        personalDatabaseProvider.overrideWithValue(personal),
        appDatabaseProvider.overrideWithValue(personal),
        spaceDatabasesProvider.overrideWith(
          (ref) => spaces = _Spaces(ref, {
            personalSpaceId: personal,
            _shop.id: shop,
            _studio.id: studio,
          }),
        ),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    c.read(spaceDatabasesProvider);
    return (c, spaces);
  }

  Future<T> read<T>(ProviderContainer c, ProviderListenable<Future<T>> p) {
    c.listen(p, (_, _) {});
    return c.read(p);
  }

  test('Your year agrees with Home, Insights and the query layer', () async {
    await seedPersonal();
    await seedBusinesses();
    final (c, _) = container();
    final review = (await read(
      c,
      yearReviewProvider((year: 2026, spaceId: personalSpaceId)).future,
    ))!;
    final f = review.now;

    // By hand.
    expect(f.moneyInMinor, kes(50000));
    expect(f.incomeMinor, kes(50000));
    expect(f.moneyOutMinor, kes(12850));
    expect(f.netCashFlowMinor, kes(37150));
    expect(f.savedMinor, kes(5000));
    expect(f.savingsRatePercent, 10);
    expect(f.borrowedMinor, kes(300));
    expect(f.debtRepaidMinor, kes(300));
    expect(f.financialCostsMinor, kes(50));

    // Home: November, the only month with records.
    final home = await read(
      c,
      homePeriodViewProvider(HomePeriod.thisMonth).future,
    );
    expect(f.moneyInMinor, home.sums.inMinor);
    expect(f.moneyOutMinor, home.sums.outMinor);
    expect(f.monthlyInMinor[10], home.sums.inMinor);
    expect(f.monthlyOutMinor[10], home.sums.outMinor);

    // Insights: the month's totals.
    final insights = (await read(c, insightsSummaryProvider.future)).current;
    expect(f.moneyInMinor, insights.totals.moneyInMinor);
    expect(f.incomeMinor, insights.totals.incomeMinor);
    expect(f.moneyOutMinor, insights.spendingMinor);

    // The query layer, for the same days.
    final queries = await read(c, ledgerQueriesProvider.future);
    final LedgerTotals year = queries
        .totals(
          FinancialScope.days(
            personalSpaceId,
            CalendarDate(2026, 1, 1),
            CalendarDate(2026, 11, 28),
          ),
        )
        .value;
    expect(f.moneyInMinor, year.moneyInMinor);
    expect(f.savedMinor, year.savingMinor);
    expect(f.debtRepaidMinor, year.debtRepaymentMinor);
  });

  test('two businesses: each on its own books, none counted twice', () async {
    await seedPersonal();
    await seedBusinesses();
    final (c, _) = container();

    final years = await read(c, yearsWithDataProvider.future);
    expect(years.unread, isEmpty);
    expect(years.years.single.year, 2026);
    expect(years.years.single.spaces.map((s) => s.name), [
      'Personal',
      'Sample Shop',
      'Sample Studio',
    ]);

    final mine = (await read(
      c,
      yearReviewProvider((year: 2026, spaceId: personalSpaceId)).future,
    ))!;
    // Both businesses, never only the first.
    expect(mine.businesses, [
      (name: 'Sample Shop', currency: 'KES', profitMinor: kes(11980)),
      (name: 'Sample Studio', currency: 'KES', profitMinor: kes(38000)),
    ]);
    // What they earned (30,000 + 40,000) is not Personal's money received.
    expect(mine.now.moneyInMinor, kes(50000));
    // It reads only as the spending personality's business share:
    // 70,000 / (50,000 + 70,000).
    expect(mine.now.pattern.businessShare, closeTo(70000 / 120000, 1e-9));

    final shopYear = (await read(
      c,
      yearReviewProvider((year: 2026, spaceId: _shop.id)).future,
    ))!;
    final b = shopYear.business!;
    expect(shopYear.isBusiness, isTrue);
    expect(b.revenueMinor, kes(30000));
    expect(b.costsMinor, kes(18020));
    expect(b.profitMinor, kes(11980));
    expect(shopYear.now.moneyInMinor, kes(30000));

    final studioYear = (await read(
      c,
      yearReviewProvider((year: 2026, spaceId: _studio.id)).future,
    ))!;
    expect(studioYear.business!.profitMinor, kes(38000));
  });

  test('a business-only person gets their business\'s story', () async {
    await seedBusinesses();
    final (c, _) = container();
    final years = await read(c, yearsWithDataProvider.future);
    expect(years.years.single.spaces.map((s) => s.id), [_shop.id, _studio.id]);
    expect(await read(c, wrapDefaultSpaceProvider(2026).future), _shop.id);
    final story = (await read(
      c,
      yearReviewProvider((year: 2026, spaceId: _shop.id)).future,
    ))!;
    expect(story.isEmpty, isFalse);
  });

  test('a space that cannot be read is named, never taken as empty', () async {
    await seedPersonal();
    await seedBusinesses();
    final (c, spaces) = container();
    spaces.unreadable.add(_studio.id);
    final years = await read(c, yearsWithDataProvider.future);
    expect(years.unread, ['Sample Studio']);
    final mine = (await read(
      c,
      yearReviewProvider((year: 2026, spaceId: personalSpaceId)).future,
    ))!;
    // Listed, with no profit rather than a made-up nought.
    final unread = mine.businesses.singleWhere(
      (b) => b.name == 'Sample Studio',
    );
    expect(unread.profitMinor, isNull);
    expect(
      mine.businesses.singleWhere((b) => b.name == 'Sample Shop').profitMinor,
      kes(11980),
    );
  });
}
