// DB-22: the budget alert notification reads what Plan reads, so a bill
// marked paid with no transaction found counts in both. Hand-worked
// figures. Synthetic data only.
//
// November 2026. Food is a day-to-day budget: its own 2,500 plus a
// monthly market basket of 1,000, so 3,500 planned. The person spent
// 2,000 at a till and marked the 1,000 basket paid in cash on 18 Nov,
// with no transaction behind it. Plan: Food 3,000 of 3,500 (85%), so
// the 80% alert is due. Read without the marked bill, as before, the
// notification saw 2,000 of 3,500 (57%) and sent nothing.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/domain/reminders/reminder_schedule.dart';
import 'package:pesaclarity/src/domain/reminders/reminder_settings.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/plan/application/plan_providers.dart';
import 'package:pesaclarity/src/features/reminders/application/reminders_controller.dart';
import 'package:pesaclarity/src/features/reminders/data/reminder_notifications.dart';

import '../../domain/fixtures.dart';
import '../../helpers/fake_reminders.dart';
import '../../helpers/test_app.dart';

void main() {
  test('a bill marked paid counts in the notification as in Plan', () async {
    final db = openTestDatabase();
    final notifications = FakeReminderNotifications();
    final now = eat(2026, 11, 20, 7);
    final account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Test M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 10, 1, 0),
            openingBalanceMinor: Value(kes(10000)),
          ),
        );
    final food = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Test food',
            type: CategoryType.expense,
            isDailySpending: const Value(true),
          ),
        );
    Future<int> plan(String name, int amount) => db
        .into(db.recurring)
        .insert(
          RecurringCompanion.insert(
            name: name,
            categoryId: Value(food),
            amountMinor: amount,
            frequency: RecurrenceFrequency.monthly,
            startDate: eat(2026, 10, 1, 0),
          ),
        );
    await plan('Food', kes(2500));
    final basket = await plan('Market basket', kes(1000));
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: eat(2026, 11, 8, 10),
            amountMinor: kes(2000),
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.till),
            categoryOverrideId: Value(food),
            source: TransactionSource.sms,
          ),
        );
    await PlanPaymentsRepository(db, clock: () => now).markPaid(
      recurringId: basket,
      dueOn: CalendarDate(2026, 11, 1),
      amountMinor: kes(1000),
      paidOn: CalendarDate(2026, 11, 18),
    );

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        reminderNotificationsProvider.overrideWithValue(notifications),
        notificationAmountsVisibleProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);
    Future<T> read<T>(ProviderListenable<Future<T>> p) async {
      container.listen(p, (_, _) {});
      return container.read(p);
    }

    final view = await read(planViewProvider(YearMonth(2026, 11)).future);
    final row = view.review.categories.singleWhere((c) => c.categoryId == food);
    expect((row.plannedMinor, row.actualMinor), (kes(3500), kes(3000)));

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
    expect(alert.title, 'Test food has used 85% of its plan');
    expect(alert.body, startsWith('Test food: KES 3,000 of 3,500 used'));
  });
}
