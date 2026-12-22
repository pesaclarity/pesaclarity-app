import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/budget/safe_to_spend.dart';
import 'package:pesaclarity/src/domain/income/payday_rule.dart';
import 'package:pesaclarity/src/domain/insights/insights_filter.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';
import 'package:pesaclarity/src/features/insights/application/insights_providers.dart';
import 'package:pesaclarity/src/features/insights/presentation/insights_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

// Tuesday 22 December 2026, 10:00 EAT.
final _now = DateTime.utc(2026, 12, 22, 7);
final _today = CalendarDate(2026, 12, 22);

/// Paid on the 29th: this cycle is 29 Nov – 28 Dec, the one before
/// 29 Oct – 28 Nov.
const _rule = MonthlyDate(29, weekend: WeekendMove.stay);

class _Rule extends PaydayRuleController {
  @override
  Future<PaydayRule?> build() async => _rule;
}

/// Spending on both sides of each cycle's edges.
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
  Future<void> spend(DateTime at, int shillings) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: at,
          amountMinor: kes(shillings),
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.till),
          source: TransactionSource.manual,
        ),
      );
  await spend(eat(2026, 10, 28, 23, 30), 1000); // before the cycle before
  await spend(eat(2026, 10, 29, 0, 30), 200); // its first day
  await spend(eat(2026, 11, 15), 300);
  await spend(eat(2026, 11, 28, 23, 30), 400); // its last day
  await spend(eat(2026, 11, 29, 0, 30), 50); // this cycle's first day
  await spend(eat(2026, 12, 22, 9), 70); // today
  await spend(eat(2026, 12, 29, 0, 30), 5000); // after this cycle
}

ProviderContainer _container(AppDatabase db) {
  final c = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => _now),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());

  group('pay cycles', () {
    test('none without a known payday', () async {
      await _seed(db);
      final c = _container(db);
      expect(await c.read(paydayProvider.future), isNull);
      expect(await c.read(payCyclesProvider.future), isEmpty);
    });

    test('this cycle is the payday span Home and Activity use', () async {
      await _seed(db);
      final c = _container(db);
      await c.read(paydayRuleProvider.notifier).use(_rule);
      final payday = await c.read(paydayProvider.future);
      final cycles = await c.read(payCyclesProvider.future);

      // Home and Activity run since payday from payday.last; Safe to spend
      // runs to the day before the next.
      expect(cycles.first.first, payday!.last);
      expect(cycles.first, payCycleOf(payday, today: _today));
      expect(cycles.first, (
        first: CalendarDate(2026, 11, 29),
        last: CalendarDate(2026, 12, 28),
      ));
      expect(cycles[1], (
        first: CalendarDate(2026, 10, 29),
        last: CalendarDate(2026, 11, 28),
      ));
    });

    test('the arrows move one cycle back and forward', () async {
      await _seed(db);
      final c = _container(db);
      await c.read(paydayRuleProvider.notifier).use(_rule);
      final cycles = await c.read(payCyclesProvider.future);
      final filter = c.read(insightsFilterProvider.notifier)
        ..setTime(InsightsTime.payCycleIn(cycles, 0)!);
      CalendarDate? start() => c.read(insightsFilterProvider).time.start;

      // No cycle after this one.
      filter.stepCycle(1, cycles);
      expect(start(), CalendarDate(2026, 11, 29));
      filter.stepCycle(-1, cycles);
      expect(start(), CalendarDate(2026, 10, 29));
      expect(
        c.read(insightsFilterProvider).time.end,
        CalendarDate(2026, 11, 28),
      );
      filter.stepCycle(-1, cycles);
      expect(start(), CalendarDate(2026, 9, 29));
      filter.stepCycle(1, cycles);
      filter.stepCycle(1, cycles);
      expect(start(), CalendarDate(2026, 11, 29));
    });

    test('totals are the transactions inside the cycle', () async {
      await _seed(db);
      final c = _container(db);
      await c.read(paydayRuleProvider.notifier).use(_rule);
      final cycles = await c.read(payCyclesProvider.future);
      c
          .read(insightsFilterProvider.notifier)
          .setTime(InsightsTime.payCycleIn(cycles, 0)!);

      var chart = await c.read(spendingChartProvider.future);
      expect(chart.window.start, CalendarDate(2026, 11, 29));
      expect(chart.window.end, CalendarDate(2026, 12, 29));
      expect(chart.totalMinor, kes(50 + 70));
      // Compared with the cycle before, edges included.
      expect(chart.previousCumulative.last, kes(200 + 300 + 400));

      c.read(insightsFilterProvider.notifier).stepCycle(-1, cycles);
      chart = await c.read(spendingChartProvider.future);
      expect(chart.totalMinor, kes(200 + 300 + 400));
    });
  });

  group('the time chip', () {
    Future<void> pumpInsights(
      WidgetTester tester, {
      required bool payday,
    }) async {
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => _now),
            if (payday) paydayRuleProvider.overrideWith(_Rule.new),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const InsightsScreen(),
          ),
        ),
      );
      await settleFrames(tester);
    }

    Future<void> openTime(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('insights-time')));
      await settleFrames(tester);
    }

    String shown(WidgetTester tester) =>
        tester.widget<Text>(find.byKey(const Key('look-back-month'))).data!;

    testAppWidgets('offers no pay cycle without a known payday', (
      tester,
    ) async {
      await tester.runAsync(() => _seed(db));
      await pumpInsights(tester, payday: false);
      await openTime(tester);
      expect(find.byKey(const Key('choice-This week')), findsOneWidget);
      expect(find.byKey(const Key('choice-Pay cycle')), findsNothing);
    });

    testAppWidgets('offers the pay cycle and steps it with the arrows', (
      tester,
    ) async {
      await tester.runAsync(() => _seed(db));
      await pumpInsights(tester, payday: true);
      await openTime(tester);
      await tester.tap(find.byKey(const Key('choice-Pay cycle')));
      await settleFrames(tester);
      await tester.ensureVisible(find.byKey(const Key('insights-time-show')));
      await settleFrames(tester);
      expect(find.text('Show 29 Nov – 28 Dec'), findsOneWidget);
      await tester.tap(find.byKey(const Key('insights-time-show')));
      await settleFrames(tester);

      expect(
        find.descendant(
          of: find.byKey(const Key('insights-time')),
          matching: find.text('Pay cycle'),
        ),
        findsOneWidget,
      );
      expect(shown(tester), '29 Nov – 28 Dec');
      // This cycle is the newest.
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('look-back-next')))
            .onPressed,
        isNull,
      );

      await tester.tap(find.byKey(const Key('look-back-previous')));
      await settleFrames(tester);
      expect(shown(tester), '29 Oct – 28 Nov');
      await tester.tap(find.byKey(const Key('look-back-next')));
      await settleFrames(tester);
      expect(shown(tester), '29 Nov – 28 Dec');
    });
  });
}
