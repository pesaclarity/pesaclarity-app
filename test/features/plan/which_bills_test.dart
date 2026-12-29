// Phase 1, Batch D, screen 6 "Which bills?" (approved 28 Dec 2026; audits
// SB-6b, S3): Water 1,000 (due 5 Dec) and Electricity 3,000 (due 20 Dec)
// share one category. A 3,000 KPLC payment on 18 Dec pays neither until it
// is placed; Plan shows "to place"; placing it on Electricity pays that
// bill only. Placing more than the payment cannot be saved.
//
// Synthetic data. Today 21 Dec 2026.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/plan/presentation/plan_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

/// Monday 21 December 2026, 09:00 EAT.
final now = DateTime.utc(2026, 12, 21, 6);

/// The category's id, Electricity's id, and the payment's.
Future<(int, int, int)> _seed(AppDatabase db) async {
  final category = await db
      .into(db.categories)
      .insert(
        CategoriesCompanion.insert(
          name: 'Power and water',
          type: CategoryType.expense,
        ),
      );
  Future<int> bill(String name, int minor, int day) => db
      .into(db.recurring)
      .insert(
        RecurringCompanion.insert(
          name: name,
          categoryId: Value(category),
          amountMinor: minor,
          frequency: RecurrenceFrequency.monthly,
          startDate: DateTime.utc(2026, 1, day),
        ),
      );
  await bill('Water', 100000, 5);
  final power = await bill('Electricity', 300000, 20);
  final account = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: DateTime.utc(2026),
        ),
      );
  final kplc = await db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: DateTime.utc(2026, 12, 18, 7),
          amountMinor: 300000,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.paybill),
          source: TransactionSource.sms,
          counterpartyName: const Value('KPLC'),
          categoryOverrideId: Value(category),
        ),
      );
  return (category, power, kplc);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _pump(WidgetTester tester, AppDatabase db) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.5;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const PlanScreen()),
    ),
  );
  await _settle(tester);
}

Future<void> _openWhichBills(
  WidgetTester tester,
  int category,
  int kplc,
) async {
  final tag = find.byKey(Key('to-place-$category'));
  await tester.scrollUntilVisible(tag, 200);
  await tester.pumpAndSettle();
  expect(find.textContaining('to place'), findsOneWidget);
  await tester.tap(tag);
  await _settle(tester);
  expect(find.text('Which payment?'), findsOneWidget);
  await tester.tap(find.byKey(Key('to-place-payment-$kplc')));
  await _settle(tester);
  expect(find.text('Which bills?'), findsOneWidget);
}

void main() {
  testAppWidgets('3,000 placed on Electricity pays Electricity, not Water', (
    tester,
  ) async {
    final db = openTestDatabase();
    final (category, power, kplc) = (await tester.runAsync(() => _seed(db)))!;
    await _pump(tester, db);
    await _openWhichBills(tester, category, kplc);

    // Two bills owe, so nothing is filled in for the person.
    final field = find.byKey(Key('which-bills-r$power-2026-12-20'));
    expect(
      tester
          .widget<TextField>(
            find.descendant(of: field, matching: find.byType(TextField)),
          )
          .controller!
          .text,
      isEmpty,
    );
    expect(find.text('Dec · due 20th · 3,000 owed'), findsOneWidget);
    await tester.enterText(field, '3000');
    await tester.pump();
    await tester.tap(find.byKey(const Key('which-bills-save')));
    await _settle(tester);

    final rows = (await tester.runAsync(
      () => db.select(db.billAllocations).get(),
    ))!;
    expect(rows, hasLength(1));
    expect(rows.single.transactionId, kplc);
    expect(rows.single.recurringId, power);
    expect(rows.single.amountMinor, 300000);
    expect(find.byKey(Key('to-place-$category')), findsNothing);
  });

  testAppWidgets('more than the payment cannot be saved', (tester) async {
    final db = openTestDatabase();
    final (category, power, kplc) = (await tester.runAsync(() => _seed(db)))!;
    await _pump(tester, db);
    await _openWhichBills(tester, category, kplc);

    await tester.enterText(
      find.byKey(Key('which-bills-r$power-2026-12-20')),
      '3000',
    );
    final water = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('which-bills-r') &&
          !(w.key! as ValueKey<String>).value.startsWith('which-bills-r$power'),
    );
    await tester.enterText(water.first, '500');
    await tester.pump();

    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('which-bills-save')))
          .onPressed,
      isNull,
    );
    final left = tester.widget<Text>(find.byKey(const Key('which-bills-left')));
    expect(left.data, contains('500'));
    expect(left.data, isNot(startsWith('500')));
  });
}
