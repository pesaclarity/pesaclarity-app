// DB-20, E9: Safe to spend gives the figure it gave before guessed
// duplicates were held out, for the same data. Rent 32,000 is marked paid
// on 1 Dec and an unrelated 32,000 send on 3 Dec is guessed as Rent, its
// question open. Before, the guess took the mark's place, so the data read
// exactly as if nothing had been marked; now the mark counts and the guess
// is held out of Rent, leaving Rent paid once: the figures below, which
// the code before this change gives too. With no mark, the guess alone no
// longer pays Rent (audit SB-6). Synthetic data.
//
// M-Pesa opens with 100,000 on 1 Nov. Food is a day-to-day budget of
// 30,000 a month; 6,000 spent on Food on 5 Dec. Rent 32,000 is a bill due
// on the 1st. Today is Thursday 10 Dec 2026. On hand: 100,000 - 32,000 -
// 6,000 = 62,000.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/domain/income/income_sources.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/home/application/safe_to_spend_provider.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

final _now = eat(2026, 12, 10, 9);

typedef _Figures = ({
  int weekdayLimit,
  int weekendLimit,
  int spentBefore,
  int? onHand,
  int bills,
  int daily,
  int days,
});

Future<_Figures> _figures({required bool marked}) async {
  final db = openTestDatabase();
  final account = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'Test M-Pesa',
          type: AccountType.mpesa,
          openingDate: eat(2026, 11, 1, 0),
          openingBalanceMinor: Value(kes(100000)),
        ),
      );
  Future<int> category(String name, {bool daily = false}) => db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          name: name,
          type: CategoryType.expense,
          isDailySpending: Value(daily),
        ),
      );
  final food = await category('Test food', daily: true);
  final rent = await category('Test rent');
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
  await bill('Food', food, kes(30000));
  final rentBill = await bill('Rent', rent, kes(32000));
  Future<void> pay(int day, int amount, {int? filedAs, int? guessedAs}) => db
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
  await pay(3, kes(32000), guessedAs: rent);
  await pay(5, kes(6000), filedAs: food);
  if (marked) {
    await PlanPaymentsRepository(db, clock: () => _now).markPaid(
      recurringId: rentBill,
      dueOn: CalendarDate(2026, 12, 1),
      amountMinor: kes(32000),
      paidOn: CalendarDate(2026, 12, 1),
    );
  }

  final c = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => _now),
    ],
  );
  addTearDown(c.dispose);
  await c.read(incomeSourcesProvider.notifier).choose({IncomeSource.salary});
  c
    ..listen(safeToSpendTodayProvider, (_, _) {})
    ..listen(untilNextMoneyProvider, (_, _) {});
  final today = (await c.read(safeToSpendTodayProvider.future))!;
  final until = (await c.read(untilNextMoneyProvider.future))!;
  return (
    weekdayLimit: today.weekdayLimitMinor,
    weekendLimit: today.weekendLimitMinor,
    spentBefore: today.spentBeforeTodayMinor,
    onHand: today.onHandMinor,
    bills: until.billsMinor,
    daily: until.dailyMinor,
    days: until.days,
  );
}

void main() {
  test('a mark with an open guessed duplicate leaves Safe to spend as it '
      'was', () async {
    final withMark = await _figures(marked: true);
    // As the code before this change (48c68d4) gives for this data: On
    // hand 62,000, 6,000 spent before today, Rent paid once so no bill
    // still due, 1,860 a day for 30 days until the next money, and
    // 1,090.90 a day today.
    expect(withMark, (
      weekdayLimit: 109090,
      weekendLimit: 109090,
      spentBefore: kes(6000),
      onHand: kes(62000),
      bills: 0,
      daily: 186000,
      days: 30,
    ));
  });

  test(
    'with no mark, the guess alone does not pay Rent (audit SB-6)',
    () async {
      // Before SB-6 this matched the marked case: the 32,000 send guessed as
      // Rent paid it. A guessed category never pays a bill on its own, so
      // Rent stays owed and set aside until the person confirms the send.
      final withoutMark = await _figures(marked: false);
      expect(withoutMark, (
        // Budget left 24,000 is below On hand less Rent (30,000): unchanged.
        weekdayLimit: 109090,
        weekendLimit: 109090,
        spentBefore: kes(6000),
        onHand: kes(62000),
        bills: kes(32000),
        // (62,000 less the 10% buffer of 6,200 and Rent 32,000) over 30 days.
        daily: (kes(62000) - kes(6200) - kes(32000)) ~/ 30,
        days: 30,
      ));
    },
  );
}
