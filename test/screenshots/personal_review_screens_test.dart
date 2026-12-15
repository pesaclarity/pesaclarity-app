// Personal Home's "Needs you" (mockup 01) and the balance check with its
// data health and loan check (mockup 03), on the synthetic balances
// scenario, for the accessibility check. Not marketing screenshots.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/domain/reader/rule_reader.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/balances/presentation/balance_check_screen.dart';
import 'package:pesaclarity/src/features/balances/presentation/balances_screen.dart';
import 'package:pesaclarity/src/features/home/presentation/home_screen.dart';
import 'package:pesaclarity/src/features/plan/presentation/plan_screen.dart';
import 'package:pesaclarity/src/features/review/application/review_providers.dart';

import '../domain/fixtures.dart';
import '../features/balances/balances_harness.dart';
import '../features/balances/gap_delete_test.dart' show seedCopy;
import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  screenshot('personal-needs-you', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedScenario(db));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => scenarioNow),
          messageReaderProvider.overrideWith(
            (ref) async => const RuleMessageReader(),
          ),
        ],
        child: shotApp(const HomeScreen()),
      ),
    );
    await snap(tester);
  });
  screenshot('personal-balance-check', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedScenario(db));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => scenarioNow),
          messageReaderProvider.overrideWith(
            (ref) async => const RuleMessageReader(),
          ),
        ],
        child: shotApp(const BalanceCheckScreen()),
      ),
    );
    await snap(tester);
    if (!checkAccessibility) {
      await snapFull(tester, variant: 'personal-balance-check');
    }
  });
  screenshot('personal-accounts-to-sort', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedScenario(db));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => scenarioNow),
          messageReaderProvider.overrideWith(
            (ref) async => const RuleMessageReader(),
          ),
        ],
        child: shotApp(const BalancesScreen()),
      ),
    );
    await snap(tester);
  });
  // Mockup 03 B: the gap sheet with Add it and Delete per item.
  screenshot('personal-gap-items', (tester) async {
    final db = openTestDatabase();
    final (_, copy) = (await tester.runAsync(() => seedCopy(db)))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => eat(2026, 11, 9, 9)),
          messageReaderProvider.overrideWith(
            (ref) async => const RuleMessageReader(),
          ),
        ],
        child: shotApp(const BalanceCheckScreen()),
      ),
    );
    await settleFrames(tester);
    final card = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('gap-'),
    );
    await tester.ensureVisible(card.first);
    await settleFrames(tester);
    await tester.tap(card.first);
    await settleFrames(tester);
    await tester.ensureVisible(find.byKey(Key('gap-delete-$copy')));
    await snap(tester);
  });

  // Mockup 17: Mark paid on a bill, and the bill once marked.
  Future<AppDatabase> rentDue() async {
    final db = openTestDatabase();
    await seedRent(db);
    return db;
  }

  Widget plan(AppDatabase db) => ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => eat(2026, 12, 5, 9)),
    ],
    child: shotApp(const PlanScreen()),
  );

  screenshot('plan-mark-paid-sheet', (tester) async {
    final db = (await tester.runAsync(rentDue))!;
    await tester.pumpWidget(plan(db));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await settleFrames(tester);
    final mark = find.text('Mark paid');
    await tester.scrollUntilVisible(mark, 200);
    await settleFrames(tester);
    await tester.tap(mark);
    await settleFrames(tester);
    await snap(tester);
  });
  screenshot('plan-marked-paid', (tester) async {
    final db = (await tester.runAsync(() async {
      final db = await rentDue();
      final rent = (await db.select(db.recurring).getSingle()).id;
      await PlanPaymentsRepository(db).markPaid(
        recurringId: rent,
        dueOn: CalendarDate(2026, 12, 1),
        amountMinor: 3200000,
        paidOn: CalendarDate(2026, 12, 1),
        reference: 'TLA4XZ91QK',
        proofText: 'TLA4XZ91QK Confirmed. Ksh32,000.00 sent.',
      );
      return db;
    }))!;
    await tester.pumpWidget(plan(db));
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await settleFrames(tester);
    await tester.scrollUntilVisible(find.text('Confirm as final'), 200);
    await settleFrames(tester);
    await snap(tester);
  });
}

/// Rent of KES 32,000 due 1 December 2026 and one M-Pesa line (made up).
Future<void> seedRent(AppDatabase db) async {
  await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: DateTime.utc(2026),
        ),
      );
  final category = await db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          name: 'Example rent',
          type: CategoryType.expense,
        ),
      );
  await db
      .into(db.recurring)
      .insert(
        RecurringCompanion.insert(
          name: 'Rent',
          categoryId: Value(category),
          amountMinor: 3200000,
          frequency: RecurrenceFrequency.monthly,
          startDate: DateTime.utc(2026, 12),
        ),
      );
}
