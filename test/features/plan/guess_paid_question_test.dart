// Audit SB-6, "Same payment?" (mockup approved 27 Dec 2026): a payment
// whose category was only guessed never pays a bill on its own. Rent stays
// unpaid with a "Same payment?" tag until the person says the send paid
// it. Yes confirms the category, which pays Rent; Not now changes nothing.
//
// Synthetic: Rent 32,000 due 1 Nov 2026, not marked paid. A 32,000 send to
// John Mwangi on 3 Nov the categoriser guessed is rent. Today 26 Nov.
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

/// Thursday 26 November 2026, 09:00 EAT.
final now = DateTime.utc(2026, 11, 26, 6);

/// The rent category's id and the send's.
Future<(int, int)> _seed(AppDatabase db) async {
  final rent = (await (db.select(
    db.categories,
  )..where((c) => c.key.equals('rent'))).getSingle()).id;
  await db
      .into(db.recurring)
      .insert(
        RecurringCompanion.insert(
          name: 'Rent',
          categoryId: Value(rent),
          amountMinor: 3200000,
          frequency: RecurrenceFrequency.monthly,
          startDate: DateTime.utc(2026, 11),
        ),
      );
  final account = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: DateTime.utc(2026),
        ),
      );
  final send = await db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: DateTime.utc(2026, 11, 3, 7),
          amountMinor: 3200000,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.sent),
          source: TransactionSource.sms,
          counterpartyName: const Value('John Mwangi'),
          autoCategoryId: Value(rent),
        ),
      );
  return (rent, send);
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

Future<int?> _override(WidgetTester tester, AppDatabase db, int id) async =>
    (await tester.runAsync(
      () => (db.select(
        db.transactions,
      )..where((t) => t.id.equals(id))).getSingle(),
    ))!.categoryOverrideId;

void main() {
  testAppWidgets('Rent stays unpaid with "Same payment?"; Yes pays it', (
    tester,
  ) async {
    final db = openTestDatabase();
    final (rent, send) = (await tester.runAsync(() => _seed(db)))!;
    await _pump(tester, db);

    final tag = find.byKey(Key('guess-paid-$rent-Rent'));
    await tester.scrollUntilVisible(tag, 200);
    await tester.pumpAndSettle();
    await tester.tap(tag);
    await _settle(tester);

    expect(find.text('Did this pay Rent?'), findsOneWidget);
    expect(find.text('John Mwangi'), findsOneWidget);
    expect(find.text('3 Nov · guessed Rent'), findsOneWidget);
    expect(find.text('Due 1 Nov'), findsOneWidget);

    await tester.tap(find.byKey(const Key('guess-paid-yes')));
    await _settle(tester);

    expect(await _override(tester, db, send), rent);
    expect(find.byKey(Key('guess-paid-$rent-Rent')), findsNothing);
    expect(find.text('Did this pay Rent?'), findsNothing);
  });

  testAppWidgets('Not now leaves Rent unpaid and the send a guess', (
    tester,
  ) async {
    final db = openTestDatabase();
    final (rent, send) = (await tester.runAsync(() => _seed(db)))!;
    await _pump(tester, db);

    final tag = find.byKey(Key('guess-paid-$rent-Rent'));
    await tester.scrollUntilVisible(tag, 200);
    await tester.pumpAndSettle();
    await tester.tap(tag);
    await _settle(tester);
    await tester.tap(find.byKey(const Key('guess-paid-not-now')));
    await _settle(tester);

    expect(await _override(tester, db, send), isNull);
    expect(find.byKey(Key('guess-paid-$rent-Rent')), findsOneWidget);
  });
}
