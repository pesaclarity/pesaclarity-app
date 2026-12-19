import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/debts/presentation/loan_detail_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

void main() {
  final today = CalendarDate(2026, 12, 5);

  /// A KCB loan of KES 100,500 at 13%, KES 5,000 expected each month, with
  /// [paid] payments of KES 5,000 by hand, one a month from January.
  Future<(AppDatabase, int)> loan(WidgetTester tester, {int paid = 1}) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() async {
      final repo = DriftDebtsRepository(db);
      final id = await repo.add(
        DebtsCompanion.insert(
          lender: 'KCB',
          type: DebtType.bankLoan,
          startingBalanceMinor: 10050000,
          annualRateBasisPoints: const Value(1300),
          minimumPaymentMinor: const Value(500000),
        ),
      );
      for (var m = 1; m <= paid; m++) {
        await repo.recordPayment(id, DateTime.utc(2026, m, 3, 9), 500000);
      }
      return id;
    }))!;
    return (db, id);
  }

  Future<void> pump(WidgetTester tester, AppDatabase db, int id) async {
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 5, 9)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: LoanDetailScreen(debtId: id),
        ),
      ),
    );
    await _settle(tester);
  }

  testAppWidgets('Record repayment takes it off what is owed; the one '
      'before moves to Earlier repayments', (tester) async {
    final (db, id) = await loan(tester);
    await pump(tester, db, id);
    // One payment is Last payment, with nothing earlier.
    expect(find.byKey(const Key('loan-repayments')), findsNothing);

    await tester.tap(find.byKey(const Key('loan-record-repayment')));
    await tester.pumpAndSettle();
    expect(find.text('Repayment'), findsOneWidget);
    // What the lender expects is filled in.
    expect(find.text('5,000'), findsWidgets);
    await tester.enterText(find.byKey(const Key('debt-pay-amount')), '3,000');
    await tester.tap(find.byKey(const Key('debt-pay-save')));
    await _settle(tester);

    final debt = (await tester.runAsync(
      () => DriftDebtsRepository(db).debts(today: today),
    ))!.single;
    expect(debt.balanceMinor, 10050000 - 500000 - 300000);
    expect(debt.payments.first.amountMinor, 300000);
    expect(find.text('Earlier repayments · 1'), findsOneWidget);
    expect(find.text('Sat, 3 Jan'), findsOneWidget);
    expect(find.text('Paid 3,000 to KCB'), findsOneWidget);
  });

  testAppWidgets('more than six earlier repayments show six, then all', (
    tester,
  ) async {
    final (db, id) = await loan(tester, paid: 9);
    await pump(tester, db, id);
    // September is Last payment; the eight before it are earlier.
    expect(find.text('Earlier repayments · 8'), findsOneWidget);
    expect(find.textContaining('3 Aug'), findsOneWidget);
    expect(find.textContaining('3 Feb'), findsNothing);
    expect(find.textContaining('3 Jan'), findsNothing);

    await tester.tap(find.byKey(const Key('loan-repayments-all')));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 Jan'), findsOneWidget);
  });
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}
