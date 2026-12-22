import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/income/payday_rule.dart';
import 'package:pesaclarity/src/domain/insights/insights_filter.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';
import 'package:pesaclarity/src/features/insights/application/insights_providers.dart';
import 'package:pesaclarity/src/features/insights/presentation/insights_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

// Tuesday 22 December 2026, 10:00 EAT. The week is Monday 21 – Sunday 27
// December; paid on the 29th, the pay cycle is 29 Nov – 28 Dec.
final _now = DateTime.utc(2026, 12, 22, 7);
const _rule = MonthlyDate(29, weekend: WeekendMove.stay);

class _Rule extends PaydayRuleController {
  @override
  Future<PaydayRule?> build() async => _rule;
}

/// Money in, spending and fees on both sides of the week's and the pay
/// cycle's edges, in November and December.
Future<void> _seed(AppDatabase db) async {
  final account = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: DateTime.utc(2026),
        ),
      );
  final salary = await db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          name: 'Test salary',
          type: CategoryType.income,
        ),
      );
  Future<void> spend(DateTime at, int shillings, {int fee = 0}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: at,
          amountMinor: kes(shillings),
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.till),
          feeMinor: Value(kes(fee)),
          source: TransactionSource.manual,
        ),
      );
  Future<void> earn(DateTime at, int shillings) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: at,
          amountMinor: kes(shillings),
          direction: TransactionDirection.inflow,
          kind: const Value(TransactionKind.received),
          categoryOverrideId: Value(salary),
          source: TransactionSource.manual,
        ),
      );
  await spend(eat(2026, 11, 28, 23, 30), 1000); // before the cycle
  await spend(eat(2026, 11, 29, 0, 30), 200, fee: 10); // its first day
  await earn(eat(2026, 11, 30), 5000);
  await spend(eat(2026, 12, 1, 0, 30), 300);
  await earn(eat(2026, 12, 5), 2000);
  await spend(eat(2026, 12, 20, 23, 30), 400); // before the week
  await spend(eat(2026, 12, 21, 0, 30), 50, fee: 5); // its first day
  await spend(eat(2026, 12, 22, 9), 70); // today
  await spend(eat(2026, 12, 28, 0, 30), 600); // after the week, in the cycle
  await spend(eat(2026, 12, 29, 0, 30), 5000); // after the cycle
}

ProviderContainer _container(AppDatabase db) {
  final c = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => _now),
      paydayRuleProvider.overrideWith(_Rule.new),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());

  Future<LedgerTotals> totalsFor(ProviderContainer c, InsightsTime t) {
    c.read(insightsFilterProvider.notifier).setTime(t);
    return c.read(insightsWindowTotalsProvider.future);
  }

  test('a month gives exactly the month summary', () async {
    await _seed(db);
    final c = _container(db);
    for (final time in [
      const InsightsTime.preset(InsightsTimeKind.thisMonth),
      InsightsTime.month(YearMonth(2026, 11)),
      const InsightsTime.preset(InsightsTimeKind.lastMonth),
    ]) {
      final totals = await totalsFor(c, time);
      final month = (await c.read(insightsSummaryProvider.future)).current;
      expect(totals.spendingMinor + totals.feesMinor, month.spendingMinor);
      expect(totals.incomeMinor, month.incomeMinor);
      expect(totals.feesMinor, month.totals.feesMinor);
      expect(totals.spendingMinor, month.totals.spendingMinor);
    }
    // And they are the months' own figures.
    final dec = await totalsFor(
      c,
      const InsightsTime.preset(InsightsTimeKind.thisMonth),
    );
    expect(dec.spendingMinor + dec.feesMinor, kes(300 + 400 + 55 + 70 + 5600));
    expect(dec.incomeMinor, kes(2000));
  });

  test('a week counts its own days, not its month', () async {
    await _seed(db);
    final c = _container(db);
    final totals = await totalsFor(
      c,
      const InsightsTime.preset(InsightsTimeKind.thisWeek),
    );
    expect(
      c.read(insightsWindowProvider).now.start,
      CalendarDate(2026, 12, 21),
    );
    expect(totals.spendingMinor + totals.feesMinor, kes(55 + 70));
    expect(totals.feesMinor, kes(5));
    expect(totals.incomeMinor, 0);
  });

  test('a pay cycle counts its own days, not its month', () async {
    await _seed(db);
    final c = _container(db);
    final cycles = await c.read(payCyclesProvider.future);
    final totals = await totalsFor(c, InsightsTime.payCycleIn(cycles, 0)!);
    expect(
      totals.spendingMinor + totals.feesMinor,
      kes(210 + 300 + 400 + 55 + 70 + 600),
    );
    expect(totals.feesMinor, kes(15));
    expect(totals.incomeMinor, kes(5000 + 2000));
  });

  testAppWidgets('the money out figure follows the period shown', (
    tester,
  ) async {
    await tester.runAsync(() => _seed(db));
    tester.view.physicalSize = const Size(800, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => _now),
          paydayRuleProvider.overrideWith(_Rule.new),
        ],
        child: MaterialApp(theme: AppTheme.light, home: const InsightsScreen()),
      ),
    );
    await settleFrames(tester);
    Finder hero(String amount) => find.descendant(
      of: find.byKey(const Key('insights-hero')),
      matching: find.text('KES $amount', findRichText: true),
    );
    expect(hero('6,425'), findsOneWidget); // December

    await tester.tap(find.byKey(const Key('insights-time')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('choice-This week')));
    await settleFrames(tester);
    await tester.ensureVisible(find.byKey(const Key('insights-time-show')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('insights-time-show')));
    await settleFrames(tester);
    expect(hero('125'), findsOneWidget);

    await tester.tap(find.byKey(const Key('insights-time')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('choice-Pay cycle')));
    await settleFrames(tester);
    await tester.ensureVisible(find.byKey(const Key('insights-time-show')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('insights-time-show')));
    await settleFrames(tester);
    expect(hero('1,635'), findsOneWidget);
  });
}
