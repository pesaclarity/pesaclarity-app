import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/domain/debts/debt.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/debts/presentation/debt_sheet.dart';
import 'package:pesaclarity/src/features/debts/presentation/interest_split.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

void main() {
  final today = CalendarDate(2026, 12, 5);

  Future<(AppDatabase, Debt)> loan(WidgetTester tester) async {
    final db = openTestDatabase();
    final debt = (await tester.runAsync(() async {
      final repo = DriftDebtsRepository(db);
      await repo.add(
        DebtsCompanion.insert(
          lender: 'KCB',
          type: DebtType.bankLoan,
          startingBalanceMinor: 10000000,
          annualRateBasisPoints: const Value(1300),
        ),
      );
      return (await repo.debts(today: today)).single;
    }))!;
    return (db, debt);
  }

  Future<void> pump(WidgetTester tester, AppDatabase db, Debt debt) async {
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: DebtSheet(today: today, debt: debt),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testAppWidgets('interest in a hand payment shows the split', (tester) async {
    final (db, debt) = await loan(tester);
    await pump(tester, db, debt);
    expect(find.byType(InterestSplit), findsNothing);
    await tester.enterText(fieldLabelled('Payment'), '5000');
    await tester.enterText(fieldLabelled(InterestText.interestInIt), '500');
    await tester.pump();
    expect(find.text(InterestText.lowers), findsOneWidget);
    expect(find.text(InterestText.spending), findsOneWidget);
    expect(find.text('4,500'), findsOneWidget);
    expect(find.text('500'), findsWidgets);
    expect(
      find.widgetWithText(OutlinedButton, 'Record a payment'),
      findsOneWidget,
    );
  });

  testAppWidgets('interest above the payment is not recorded', (tester) async {
    final (db, debt) = await loan(tester);
    await pump(tester, db, debt);
    await tester.enterText(fieldLabelled('Payment'), '5000');
    await tester.enterText(fieldLabelled(InterestText.interestInIt), '6000');
    await tester.pump();
    expect(find.byType(InterestSplit), findsNothing);
    await tester.tap(find.text('Record a payment'));
    await tester.pump();
    expect(find.text(InterestText.tooMuch), findsOneWidget);
    final payments = await tester.runAsync(
      () => db.select(db.loanPayments).get(),
    );
    expect(payments, isEmpty);
  });
}
