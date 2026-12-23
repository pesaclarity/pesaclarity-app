// DB-20, owner decision (23 Dec 2026): while "Same payment?" is open under
// a bill marked paid, only "Yes, same" and "No" show. Match now (which does
// what Yes does), Confirm as final, Attach proof and Undo wait until the
// question is answered; then the row is as before. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/plan/presentation/plan_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

/// Thursday 26 November 2026, 09:00 EAT.
final now = DateTime.utc(2026, 11, 26, 6);

const _question = 'A payment like this came. Same payment?';
const _others = ['Match now', 'Confirm as final', 'Attach proof', 'Undo'];

/// Rent 32,000 marked paid on 1 Nov, and a 32,000 send on 3 Nov the
/// categoriser guessed is rent: its question is open. The payment's id.
Future<int> _seed(AppDatabase db) async {
  final rent = (await (db.select(
    db.categories,
  )..where((c) => c.key.equals('rent'))).getSingle()).id;
  final bill = await db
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
  final id = await PlanPaymentsRepository(db, clock: () => now).markPaid(
    recurringId: bill,
    dueOn: CalendarDate(2026, 11, 1),
    amountMinor: 3200000,
    paidOn: CalendarDate(2026, 11, 1),
  );
  await db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: DateTime.utc(2026, 11, 3, 7),
          amountMinor: 3200000,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.sent),
          source: TransactionSource.sms,
          autoCategoryId: Value(rent),
        ),
      );
  return id;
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

void main() {
  for (final (answer, key, matched) in [
    ('No', 'same-payment-no', false),
    ('Yes, same', 'same-payment-yes', true),
  ]) {
    testAppWidgets('Same payment? open shows only Yes and No; "$answer" '
        'brings the row back', (tester) async {
      final db = openTestDatabase();
      final id = (await tester.runAsync(() => _seed(db)))!;
      await _pump(tester, db);

      final question = find.text(_question);
      await tester.scrollUntilVisible(question, 200);
      await tester.pumpAndSettle();
      expect(find.byKey(Key('same-payment-yes-$id')), findsOneWidget);
      expect(find.byKey(Key('same-payment-no-$id')), findsOneWidget);
      for (final other in _others) {
        expect(find.text(other), findsNothing, reason: other);
      }

      await tester.ensureVisible(find.byKey(Key('$key-$id')));
      await tester.tap(find.byKey(Key('$key-$id')));
      await _settle(tester);

      expect(find.text(_question), findsNothing);
      expect(find.text('Yes, same'), findsNothing);
      final row = find.byKey(Key('marked-paid-$id'));
      await tester.scrollUntilVisible(row, 200);
      await tester.pumpAndSettle();
      Finder inRow(String text) =>
          find.descendant(of: row, matching: find.text(text));
      // Matched: nothing left to match or confirm; proof and Undo stay.
      expect(inRow('Match now'), matched ? findsNothing : findsOneWidget);
      expect(
        inRow('Confirm as final'),
        matched ? findsNothing : findsOneWidget,
      );
      expect(inRow('Attach proof'), findsOneWidget);
      expect(inRow('Undo'), findsOneWidget);
      final row0 = (await tester.runAsync(
        () => db.select(db.planPayments).getSingle(),
      ))!;
      expect(row0.matchedTransactionId == null, !matched);
    });
  }
}
