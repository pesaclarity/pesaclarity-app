import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart'
    hide BudgetItem;
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/domain/forecast/cash_flow_forecast.dart';
import 'package:pesaclarity/src/domain/plan/plan_inputs.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';

// Audit SB-7, made-up money: today Saturday 10 October 2026, Safe to spend
// plans the next 7 days. September's unpaid 5,000 was carried into
// October with no due date, so it is due any day. It used to be put on 31
// October, after the 7 days, and not set aside at all.

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    UserTimeZone.set(nairobiUtcOffset);
    db = AppDatabase(NativeDatabase.memory());
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        // Saturday 10 October 2026, 08:00 EAT.
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 10, 10, 5)),
      ],
    );
    await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingBalanceMinor: const Value(10000000),
            openingDate: DateTime.utc(2026, 9),
          ),
        );
    final category = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Example school fees',
            type: CategoryType.expense,
          ),
        );
    await DriftPlanRepository(db).saveBudgetItem(
      BudgetItem(
        month: YearMonth(2026, 10),
        name: 'School fees (September)',
        categoryId: category,
        amountMinor: 500000,
        kind: BudgetItemKind.carriedArrears,
      ),
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
    UserTimeZone.resetToDevice();
  });

  test('an arrear with no due date is set aside now', () async {
    final plan = (await container.read(untilNextMoneyProvider.future))!;
    expect(plan.bills.map((b) => (b.name, b.due, b.amountMinor)), [
      ('School fees (September)', CalendarDate(2026, 10, 10), 500000),
    ]);
    expect(plan.billsMinor, 500000);
  });

  test('the forecast still draws it on the month\'s last day', () async {
    final plan = await DriftPlanRepository(db).monthPlan(YearMonth(2026, 10));
    final flows = scheduledFlows(
      plan,
      const [],
      today: CalendarDate(2026, 10, 10),
    );
    expect(flows.map((f) => (f.date, f.anyDay)), [
      (CalendarDate(2026, 10, 31), true),
    ]);
  });
}
