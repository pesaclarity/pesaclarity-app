// Lineage L1 (personal): Plan payments (plan_payments, "marked paid")
// count as budget actuals outside the transactions and the journal.
//
// MonthReview.of (lib/src/domain/plan/month_plan.dart:345) starts its
// actuals from `markedPaidMinor`; planViewProvider feeds it from
// PlanPaymentsRepository. Insights, Home and the journal never see that
// money, so for the same month and category Plan's actual and Insights'
// spending disagree. Matching a marked payment to a transaction is by
// amount and a ±3-day window on any account
// (plan_payments_repository.dart:189-235), so an unrelated purchase of the
// same amount silently becomes the bill.
//
// Synthetic: rent of KES 32,000 to EXAMPLE LANDLORD, due 1 Dec 2026,
// marked paid from an account not in the app.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/insights/insights_filter.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/insights/application/insights_providers.dart';
import 'package:pesaclarity/src/features/plan/application/plan_providers.dart';

import '../test/helpers/test_app.dart';

final _december = YearMonth(2026, 12);
final _now = DateTime.utc(2026, 12, 5, 9);

void main() {
  late AppDatabase db;
  late PlanPaymentsRepository payments;
  late ProviderContainer container;
  late int account;
  late int rentCategory;
  late int phoneCategory;
  late int rent;

  setUp(() async {
    db = openTestDatabase();
    payments = PlanPaymentsRepository(db, clock: () => _now);
    account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Example Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026),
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
    phoneCategory = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Example electronics',
            type: CategoryType.expense,
          ),
        );
    rent = await DriftPlanRepository(db).saveRecurring(
      name: 'Rent',
      categoryId: rentCategory,
      amountMinor: 3200000,
      frequency: RecurrenceFrequency.monthly,
      startDate: CalendarDate(2026, 12, 1),
    );
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<Map<int?, int>> planActuals() async {
    container.invalidate(planViewProvider(_december));
    final view = await container.read(planViewProvider(_december).future);
    return {
      for (final c in view.review.categories) c.categoryId: c.actualMinor,
    };
  }

  Future<int> insightsSpending() async {
    container
        .read(insightsFilterProvider.notifier)
        .setTime(InsightsTime.month(_december));
    container.invalidate(insightsSummaryProvider);
    final s = await container.read(insightsSummaryProvider.future);
    return s.current.totals.spendingMinor;
  }

  Future<void> markRent() => payments.markPaid(
    recurringId: rent,
    dueOn: CalendarDate(2026, 12, 1),
    amountMinor: 3200000,
    paidOn: CalendarDate(2026, 12, 1),
  );

  test("Plan's December actual equals Insights' December spending for the same "
      'categories', () async {
    await markRent();
    final plan = await planActuals();
    final planSpending = plan.values.fold(0, (a, b) => a + b);
    final insights = await insightsSpending();
    expect(
      planSpending,
      insights,
      reason:
          'Plan actual ${planSpending / 100} vs Insights spending '
          '${insights / 100}: the marked-paid rent is a budget actual that '
          'no transaction, journal posting or Insights figure holds',
    );
  });

  test('an unrelated purchase of the same amount does not become the rent '
      'payment', () async {
    await markRent();
    expect((await planActuals())[rentCategory], 3200000);
    // 2 Dec: a phone bought at EXAMPLE PHONES for the same 32,000, filed
    // under electronics. Nothing links it to the rent.
    await DriftTransactionsRepository(db).add(
      TransactionsCompanion.insert(
        accountId: account,
        occurredAt: DateTime.utc(2026, 12, 2, 8),
        amountMinor: 3200000,
        direction: TransactionDirection.outflow,
        kind: const Value(TransactionKind.till),
        source: TransactionSource.sms,
        counterpartyName: const Value('EXAMPLE PHONES'),
        receiptNo: const Value('TLB0000001'),
        categoryOverrideId: Value(phoneCategory),
      ),
    );
    final plan = await planActuals();
    expect(
      plan[rentCategory],
      3200000,
      reason:
          'rent actual ${(plan[rentCategory] ?? 0) / 100}: the phone '
          'purchase was matched to the marked-paid rent by amount alone',
    );
    expect(plan[phoneCategory], 3200000);
  });
}
