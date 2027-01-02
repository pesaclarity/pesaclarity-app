import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/home/application/cash_flow_forecast_provider.dart';
import 'package:pesaclarity/src/features/home/application/upcoming_bills_provider.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';

// Made-up money: rent of KES 32,000 due Wednesday 28 October 2026, paid
// from an account not in the app and marked paid in Plan (mockup 17).
// Once marked paid it is not still due anywhere on Home.

final _dueOn = CalendarDate(2026, 10, 28);

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late int mpesa;
  late int rentCategory;
  late int rent;

  setUp(() async {
    UserTimeZone.set(nairobiUtcOffset);
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        // Monday 26 October 2026, 08:00 EAT.
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 26, 5)),
      ],
    );
    mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingBalanceMinor: const Value(10000000),
            openingDate: DateTime.utc(2026, 9),
          ),
        );
    rentCategory = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Example rent',
            type: CategoryType.expense,
          ),
        );
    rent = await DriftPlanRepository(db).saveRecurring(
      name: 'Rent',
      categoryId: rentCategory,
      amountMinor: 3200000,
      frequency: RecurrenceFrequency.monthly,
      startDate: _dueOn,
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    UserTimeZone.resetToDevice();
  });

  Future<int> markRentPaid() => container
      .read(planPaymentsRepositoryProvider)
      .markPaid(
        recurringId: rent,
        dueOn: _dueOn,
        amountMinor: 3200000,
        paidOn: CalendarDate(2026, 10, 26),
      );

  Future<void> rentMessageComes() => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: DateTime.utc(2026, 10, 26, 6),
          amountMinor: 3200000,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.paybill),
          source: TransactionSource.sms,
          categoryOverrideId: Value(rentCategory),
        ),
      );

  Future<T> fresh<T>(FutureProvider<T> provider) {
    container.invalidate(provider);
    return container.read(provider.future);
  }

  Future<int> charges() async =>
      (await fresh(cashFlowForecastProvider))!.days
          .fold<int>(0, (sum, d) => sum + d.chargesMinor);

  test('safe to spend no longer keeps back a bill marked paid', () async {
    final before = (await fresh(untilNextMoneyProvider))!;
    expect(before.billsMinor, 3200000);

    await markRentPaid();
    final after = (await fresh(untilNextMoneyProvider))!;
    expect(after.billsMinor, 0);
    expect(after.bills, isEmpty);
    // Nothing moved: the money on hand is the same.
    expect(after.onHandMinor, before.onHandMinor);
  });

  test('Coming up and the forecast leave out a bill marked paid', () async {
    expect(
      (await fresh(upcomingBillsProvider)).map((b) => b.name),
      contains('Rent'),
    );
    expect(await charges(), 3200000);

    await markRentPaid();
    expect(
      (await fresh(upcomingBillsProvider)).map((b) => b.name),
      isNot(contains('Rent')),
    );
    expect(await charges(), 0);
  });

  test('when its message comes, the bill still counts once', () async {
    await markRentPaid();
    await rentMessageComes();
    final plan = (await fresh(untilNextMoneyProvider))!;
    expect(plan.billsMinor, 0);
    expect(await charges(), 0);
  });

  // Audit SB-12: marked paid from M-Pesa, which the app reads, but no
  // message yet. The 32,000 is still in M-Pesa's balance, so it stays set
  // aside until the transaction comes.
  Future<int> markRentPaidFromMpesa() => container
      .read(planPaymentsRepositoryProvider)
      .markPaid(
        recurringId: rent,
        dueOn: _dueOn,
        amountMinor: 3200000,
        paidOn: CalendarDate(2026, 10, 26),
        accountId: mpesa,
      );

  test('SB-12: a mark from a tracked account waiting for its message '
      'keeps the bill set aside', () async {
    final before = (await fresh(untilNextMoneyProvider))!;
    await markRentPaidFromMpesa();
    final after = (await fresh(untilNextMoneyProvider))!;
    expect(after.billsMinor, 3200000);
    expect(after.onHandMinor, before.onHandMinor);
  });

  test('SB-12: once its message comes, nothing is set aside twice', () async {
    await markRentPaidFromMpesa();
    // At 07:00, before the clock's 08:00, so it is in M-Pesa's balance now.
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: DateTime.utc(2026, 10, 26, 4),
            amountMinor: 3200000,
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.paybill),
            source: TransactionSource.sms,
            categoryOverrideId: Value(rentCategory),
          ),
        );
    final after = (await fresh(untilNextMoneyProvider))!;
    // The transaction counts against the bill; the mark no longer holds
    // anything back.
    expect(after.billsMinor, 0);
    expect(after.bills, isEmpty);
  });

  test('undone, the bill is due again', () async {
    final id = await markRentPaid();
    await container.read(planPaymentsRepositoryProvider).undo(id);
    expect((await fresh(untilNextMoneyProvider))!.billsMinor, 3200000);
  });

  test('Home follows a bill being marked paid without a refresh', () async {
    container.listen(upcomingBillsProvider, (_, _) {});
    expect(
      (await container.read(upcomingBillsProvider.future)).map((b) => b.name),
      contains('Rent'),
    );
    await markRentPaid();
    await pumpEventQueue();
    expect(
      (await container.read(upcomingBillsProvider.future)).map((b) => b.name),
      isNot(contains('Rent')),
    );
  });
}
