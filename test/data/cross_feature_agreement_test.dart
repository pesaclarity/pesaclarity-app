// One November, read through Home, Insights (totals, chart and category
// breakdown), Plan, the budget alert notification and Balances. For the
// same space, month, currency and definitions they agree to the shilling
// on what came in, what went out and what each category got, and the
// Balances total is On hand (Fuliza tracked, no money on its way).
// Figures worked out by hand. Synthetic data only.
//
// M-Pesa opens with 2,000 and KCB with 10,000.
// - 2 Nov: salary 50,000 into KCB.
// - 3 Nov: KCB sends M-Pesa 20,000, fee 30 (an own transfer).
// - 4 Nov: rent 12,000 by paybill from M-Pesa, filed as Rent by the person.
// - 6 Nov: Fuliza draws 300; 7 Nov: 300 paid back, nothing left owed.
// - 8 Nov: food 800 at a till, filed as Food by the person.
// - 15 Nov: 1,200 at a till the categoriser files as Food.
// Plan: Food is a day-to-day budget of 2,500; Rent a bill of 12,000.
//
// Money in 50,000. Spending: Rent 12,000, Food 800 + 1,200 = 2,000, so
// 14,000, and fees 30: money out 14,030.
// M-Pesa holds 2,000 + 20,000 - 12,000 + 300 - 300 - 800 - 1,200 = 8,000.
// KCB holds 10,000 + 50,000 - 20,000 - 30 = 39,970. Total 47,970.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/insights/insights_filter.dart';
import 'package:pesaclarity/src/domain/insights/spending_charts.dart';
import 'package:pesaclarity/src/domain/reminders/reminder_schedule.dart';
import 'package:pesaclarity/src/domain/reminders/reminder_settings.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';
import 'package:pesaclarity/src/features/insights/application/insights_providers.dart';
import 'package:pesaclarity/src/features/plan/application/plan_providers.dart';
import 'package:pesaclarity/src/features/reminders/application/reminders_controller.dart';
import 'package:pesaclarity/src/features/reminders/data/reminder_notifications.dart';

import '../domain/fixtures.dart';
import '../helpers/fake_reminders.dart';
import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late FakeReminderNotifications notifications;
  late int food;
  late int rent;
  final now = eat(2026, 11, 28, 7);
  final month = YearMonth(2026, 11);

  setUp(() async {
    db = openTestDatabase();
    notifications = FakeReminderNotifications();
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
    final mpesa = await account('Test M-Pesa', AccountType.mpesa, kes(2000));
    final kcb = await account('Test KCB', AccountType.bank, kes(10000));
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
    food = await category('Test food', CategoryType.expense, daily: true);
    rent = await category('Test rent', CategoryType.expense);
    Future<void> plan(String name, int categoryId, int amount) => db
        .into(db.recurring)
        .insert(
          RecurringCompanion.insert(
            name: name,
            categoryId: Value(categoryId),
            amountMinor: amount,
            frequency: RecurrenceFrequency.monthly,
            startDate: eat(2026, 10, 1, 0),
          ),
        );
    await plan('Food', food, kes(2500));
    await plan('Rent', rent, kes(12000));

    Future<int> add(
      int account,
      int day,
      int amount,
      TransactionDirection direction,
      TransactionKind kind, {
      int fee = 0,
      int? filedAs,
      int? guessedAs,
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
            categoryOverrideId: Value(filedAs),
            autoCategoryId: Value(guessedAs),
            source: TransactionSource.sms,
            owedAfterMinor: Value(owedAfter),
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
    await add(mpesa, 6, kes(300), inn, TransactionKind.fulizaDraw);
    await add(
      mpesa,
      7,
      kes(300),
      out,
      TransactionKind.fulizaRepayment,
      owedAfter: 0,
    );
    await add(mpesa, 8, kes(800), out, TransactionKind.till, filedAs: food);
    await add(mpesa, 15, kes(1200), out, TransactionKind.till, guessedAs: food);

    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        reminderNotificationsProvider.overrideWithValue(notifications),
        notificationAmountsVisibleProvider.overrideWithValue(true),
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

  test('Home, Insights, Plan, the notification and Balances agree', () async {
    final spentOn = {food: kes(800 + 1200), rent: kes(12000)};
    final spending = kes(14000);
    final fees = kes(30);

    // Home: this month's money in and out.
    final home = await read(
      homePeriodViewProvider(HomePeriod.thisMonth).future,
    );
    expect(home.sums.inMinor, kes(50000));
    expect(home.sums.outMinor, spending + fees);

    // Insights: the month's totals, its chart and each breakdown.
    final insights = (await read(insightsSummaryProvider.future)).current;
    expect(insights.totals.moneyInMinor, kes(50000));
    expect(insights.totals.incomeMinor, kes(50000));
    expect(insights.spendingMinor, spending + fees);
    final chart = await read(spendingChartProvider.future);
    for (final MapEntry(key: id, value: minor) in spentOn.entries) {
      expect(
        chart.slices
            .where((s) => s.key == CategorySlice(id))
            .single
            .amountMinor,
        minor,
      );
      final breakdown = await read(
        categoryBreakdownProvider((id, const InsightsFilter())).future,
      );
      expect(breakdown.totalMinor, minor);
    }

    // Plan: what each category got.
    final plan = await read(planViewProvider(month).future);
    final actual = {
      for (final c in plan.review.categories) c.categoryId: c.actualMinor,
    };
    for (final MapEntry(key: id, value: minor) in spentOn.entries) {
      expect(actual[id], minor);
    }

    // The budget alert notification: Food used 2,000 of 2,500, 80%.
    await DriftAppSettingsRepository(db).writeJson(
      RemindersController.settingsKey,
      const ReminderSettings()
          .copyWith(enabled: true, budgetAlertAmountsOnLockScreen: true)
          .toJson(),
    );
    await read(remindersControllerProvider.future);
    await container.read(reminderSyncProvider).sync();
    final alert = notifications.shown
        .where((r) => r.kind == ReminderKind.budget)
        .single;
    expect(alert.title, 'Test food has used 80% of its plan');
    expect(alert.body, startsWith('Test food: KES 2,000 of 2,500 used'));

    // Balances: the total is On hand.
    final overview = await read(balancesOverviewProvider.future);
    final onHand = (await read(onHandProvider.future))!;
    expect(overview.waiting, isEmpty);
    expect(overview.totalMinor('KES'), kes(8000 + 39970));
    expect(onHand.accountsMinor, overview.totalMinor('KES'));
  });
}
