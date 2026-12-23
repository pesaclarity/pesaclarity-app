// DB-20, owner decision (23 Dec 2026): while a bill marked paid has a
// guessed duplicate whose "same payment?" question is open, the mark
// counts and the guess is held out of the bill's category, so the payment
// counts once. Yes matches the guess to the mark; No lets the guess count
// as any other payment. Plan and notifications agree in every state.
// Synthetic data; figures by hand.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/reminders/reminder_schedule.dart';
import 'package:pesaclarity/src/domain/reminders/reminder_settings.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/home/application/home_period_providers.dart';
import 'package:pesaclarity/src/features/plan/application/plan_providers.dart';
import 'package:pesaclarity/src/features/reminders/application/reminders_controller.dart';
import 'package:pesaclarity/src/features/reminders/data/reminder_notifications.dart';

import '../../domain/fixtures.dart';
import '../../helpers/fake_reminders.dart';
import '../../helpers/test_app.dart';

enum _Answer { open, yes, no }

void main() {
  late AppDatabase db;
  late PlanPaymentsRepository payments;
  late ProviderContainer container;
  late FakeReminderNotifications notifications;
  late int account;
  final now = eat(2026, 12, 10, 9);
  final december = YearMonth(2026, 12);

  setUp(() async {
    db = openTestDatabase();
    notifications = FakeReminderNotifications();
    payments = PlanPaymentsRepository(db, clock: () => now);
    account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Test M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 11, 1, 0),
            openingBalanceMinor: Value(kes(100000)),
          ),
        );
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        reminderNotificationsProvider.overrideWithValue(notifications),
        notificationAmountsVisibleProvider.overrideWithValue(true),
      ],
    );
    addTearDown(container.dispose);
  });
  tearDown(() => db.close());

  Future<T> read<T>(ProviderListenable<Future<T>> p) async {
    container.listen(p, (_, _) {});
    return container.read(p);
  }

  Future<int> category(String name, {bool daily = false}) => db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          name: name,
          type: CategoryType.expense,
          isDailySpending: Value(daily),
        ),
      );

  Future<int> bill(String name, int categoryId, int amount) => db
      .into(db.recurring)
      .insert(
        RecurringCompanion.insert(
          name: name,
          categoryId: Value(categoryId),
          amountMinor: amount,
          frequency: RecurrenceFrequency.monthly,
          startDate: eat(2026, 11, 1, 0),
        ),
      );

  Future<int> pay(int day, int amount, {int? filedAs, int? guessedAs}) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: eat(2026, 12, day, 10),
          amountMinor: amount,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.sent),
          source: TransactionSource.sms,
          categoryOverrideId: Value(filedAs),
          autoCategoryId: Value(guessedAs),
        ),
      );

  Future<int> markPaid(int recurringId, int amount) => payments.markPaid(
    recurringId: recurringId,
    dueOn: CalendarDate(2026, 12, 1),
    amountMinor: amount,
    paidOn: CalendarDate(2026, 12, 1),
  );

  Future<void> answer(int id, _Answer a) async {
    switch (a) {
      case _Answer.open:
        break;
      case _Answer.yes:
        expect(await payments.sameAsGuess(id), isTrue);
      case _Answer.no:
        await payments.notSamePayment(id);
    }
  }

  Future<int> planActual(int categoryId) async {
    container.invalidate(planViewProvider(december));
    final view = await read(planViewProvider(december).future);
    return view.review.categories
        .singleWhere((c) => c.categoryId == categoryId)
        .actualMinor;
  }

  // Rent 32,000 marked paid on 1 Dec; an unrelated 32,000 send on 3 Dec
  // the categoriser files as Rent.
  for (final (state, rentActual, marked, outside, homeOut) in [
    // Open: the mark counts, the guess is held out of Rent. Home counts
    // the real send, not the mark: 32,000 out.
    (_Answer.open, kes(32000), kes(32000), <int>[], kes(32000)),
    // Yes: the send is the rent; the mark stops counting.
    (_Answer.yes, kes(32000), 0, <int>[], kes(32000)),
    // No: two payments, both count.
    (_Answer.no, kes(64000), kes(32000), [kes(32000)], kes(64000)),
  ]) {
    test('Rent marked paid and a guessed 32,000 send, ${state.name}: Rent '
        '${rentActual ~/ 100}', () async {
      final rent = await category('Test rent');
      final rentBill = await bill('Rent', rent, kes(32000));
      final id = await markPaid(rentBill, kes(32000));
      final guess = await pay(3, kes(32000), guessedAs: rent);

      final before = await payments.openGuesses();
      expect(before, {id: guess}, reason: 'asked, never decided alone');
      await answer(id, state);

      expect(await planActual(rent), rentActual);
      final view = await read(planViewProvider(december).future);
      expect(await payments.markedPaidMinor(view.review.plan), {
        if (marked > 0) rent: marked,
      });
      expect(
        (await payments.markedPaid(view.review.plan)).heldOut,
        state == _Answer.open ? {guess} : isEmpty,
      );
      expect(view.openGuesses, state == _Answer.open ? {id: guess} : isEmpty);
      final out = await payments.outsidePayments(
        from: december.startInstant,
        to: december.endInstant,
      );
      expect(out.map((e) => e.amountMinor), outside);
      final home = await read(
        homePeriodViewProvider(HomePeriod.thisMonth).future,
      );
      expect(home.sums.outMinor, homeOut);
    });
  }

  // Notifications and Plan agree in each state. Food is a day-to-day
  // budget of 2,500 plus a 1,000 market basket, 3,500 planned; 2,000 spent
  // on Food as the person filed it, the basket marked paid on 1 Dec, and a
  // 1,000 send on 3 Dec the categoriser files as Food.
  for (final (state, foodActual, title, body) in [
    (
      _Answer.open,
      kes(3000),
      'Test food has used 85% of its plan',
      'Test food: KES 3,000 of 3,500 used',
    ),
    (
      _Answer.yes,
      kes(3000),
      'Test food has used 85% of its plan',
      'Test food: KES 3,000 of 3,500 used',
    ),
    (
      _Answer.no,
      kes(4000),
      'Test food is over its plan',
      'Test food: KES 4,000 of 3,500 used, 500 over',
    ),
  ]) {
    test('Plan and the notification agree, ${state.name}: Food '
        '${foodActual ~/ 100} of 3,500', () async {
      final food = await category('Test food', daily: true);
      await bill('Food', food, kes(2500));
      final basket = await bill('Market basket', food, kes(1000));
      await pay(2, kes(2000), filedAs: food);
      final id = await markPaid(basket, kes(1000));
      await pay(3, kes(1000), guessedAs: food);
      expect(await payments.openGuesses(), hasLength(1));
      await answer(id, state);

      expect(await planActual(food), foodActual);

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
      expect(alert.title, title);
      expect(alert.body, startsWith(body));
    });
  }
}
