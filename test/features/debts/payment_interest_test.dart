import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/domain/debts/next_due.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/debts/presentation/interest_split.dart';
import 'package:pesaclarity/src/features/debts/presentation/loan_detail_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

void main() {
  final today = CalendarDate(2026, 12, 5);

  /// A KCB loan at 13% with KES 95,500 owed after a KES 5,000 payment by
  /// hand on 3 Dec.
  Future<(AppDatabase, int)> loan(WidgetTester tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() async {
      final repo = DriftDebtsRepository(db);
      final id = await repo.add(
        DebtsCompanion.insert(
          lender: 'KCB',
          type: DebtType.bankLoan,
          startingBalanceMinor: 10050000,
          annualRateBasisPoints: const Value(1300),
        ),
      );
      await repo.recordPayment(id, DateTime.utc(2026, 12, 3, 9), 500000);
      return id;
    }))!;
    return (db, id);
  }

  Future<void> pump(WidgetTester tester, AppDatabase db, int id) async {
    await tester.binding.setSurfaceSize(const Size(400, 1600));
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
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
  }

  Future<RepaymentRef?> lastRef(AppDatabase db, WidgetTester tester) async =>
      (await tester.runAsync(
        () => DriftDebtsRepository(db).debts(today: today),
      ))!.single.lastPaymentRef;

  testAppWidgets('the last payment offers Add interest, with a suggestion', (
    tester,
  ) async {
    final (db, id) = await loan(tester);
    await pump(tester, db, id);
    expect(find.text(InterestText.allPrincipal), findsOneWidget);
    await tester.tap(find.text(InterestText.addInterest));
    await tester.pumpAndSettle();
    expect(find.text(InterestText.sheetTitle), findsOneWidget);
    // 13% a year on 95,500 for one month, rounded.
    expect(find.text('1035'), findsOneWidget);
    expect(find.textContaining('Suggested KES 1,035'), findsOneWidget);
    expect(find.text('3,965'), findsOneWidget);
    expect(find.text(InterestText.clear), findsNothing);

    await tester.enterText(
      find.byKey(const Key('payment-interest')).first,
      '6000',
    );
    await tester.tap(find.byKey(const Key('payment-interest-save')));
    await tester.pump();
    expect(find.text(InterestText.tooMuch), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('payment-interest')).first,
      '1000',
    );
    await tester.tap(find.byKey(const Key('payment-interest-save')));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    final ref = await lastRef(db, tester);
    expect(ref!.interestMinor, 100000);
    final debt = (await tester.runAsync(
      () => DriftDebtsRepository(db).debts(today: today),
    ))!.single;
    expect(debt.balanceMinor, 9650000);
  });

  testAppWidgets('Clear interest makes it all principal again', (tester) async {
    final (db, id) = await loan(tester);
    final ref = await lastRef(db, tester);
    await tester.runAsync(
      () =>
          DriftDebtsRepository(db)
              .setHandPaymentInterest(ref!.handPaymentId!, 50000),
    );
    await pump(tester, db, id);
    expect(find.text('Interest KES 500'), findsOneWidget);
    await tester.tap(find.text(InterestText.editInterest));
    await tester.pumpAndSettle();
    expect(find.text('500'), findsWidgets);
    await tester.tap(find.byKey(const Key('payment-interest-clear')));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump();
    }
    expect((await lastRef(db, tester))!.interestMinor, isNull);
  });
}
