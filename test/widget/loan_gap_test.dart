// The loan screen's question about a gap between the lender's stated
// balance and the person's records (owner decision, 24 Dec 2026).
// Synthetic loan: invented lender, amounts and dates.
//
// A KCB loan of 20,000; 2,500 repaid from KCB on 20 Nov, whose message says
// 12,000 is left. The records add up to 20,000 - 2,500 = 17,500; the
// lender's 12,000 is what shows.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/loan_ledger.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/features/debts/presentation/debts_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../helpers/app_fonts.dart';
import '../helpers/goals_harness.dart' show settle;

void main() {
  late AppDatabase db;

  setUpAll(loadAppFonts);
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> kcbLoan() async {
    final account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'KCB',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026),
            institutionId: const Value('kcb'),
          ),
        );
    final debt = await db
        .into(db.debts)
        .insert(
          DebtsCompanion.insert(
            lender: 'KCB loan',
            type: DebtType.bankLoan,
            startingBalanceMinor: 2000000,
            minimumPaymentMinor: const Value(250000),
          ),
        );
    final paidAt = DateTime.utc(2026, 11, 20, 6, 14);
    final repayment = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account,
            occurredAt: paidAt,
            amountMinor: 250000,
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.loanRepayment),
            source: TransactionSource.sms,
            debtId: Value(debt),
          ),
        );
    final asOf = paidAt.add(const Duration(seconds: 1));
    await (db.update(db.debts)..where((d) => d.id.equals(debt))).write(
      DebtsCompanion(
        balanceMinor: const Value(1200000),
        balanceAsOf: Value(asOf),
      ),
    );
    // As reading the message records it (linkLoanRepayment).
    await observeDebtBalance(
      db,
      debtId: debt,
      balanceMinor: 1200000,
      at: asOf,
      transactionId: repayment,
      recordedAt: paidAt,
    );
  }

  Future<void> openLoan(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 2, 6)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: AppTheme.light, home: const DebtsScreen()),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('KCB loan'));
    await settle(tester);
  }

  testWidgets('asks whether the gap was repaid outside messages, under the '
      "lender's balance", (tester) async {
    await tester.runAsync(kcbLoan);
    await openLoan(tester);

    expect(find.text('KES 12,000'), findsOneWidget);
    expect(find.text('Repaid outside messages?'), findsOneWidget);
    expect(find.text('Your records: KES 17,500'), findsOneWidget);
    // The Same repayment card's style: an outlined primary, no icon.
    expect(find.widgetWithText(OutlinedButton, 'Yes'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'No'), findsOneWidget);
    expect(find.byKey(const Key('loan-your-records')), findsNothing);
    final card = tester.getRect(find.byKey(const Key('loan-gap-1')));
    expect(
      card.top,
      greaterThan(tester.getRect(find.text('Outstanding balance')).bottom),
    );
  });

  testWidgets('Yes: the question goes, the balance stays 12,000 and the '
      'records are corrected', (tester) async {
    await tester.runAsync(kcbLoan);
    await openLoan(tester);

    await tester.tap(find.byKey(const Key('loan-gap-yes')));
    await settle(tester);

    expect(find.text('Repaid outside messages?'), findsNothing);
    expect(find.text('KES 12,000'), findsOneWidget);
    expect(find.byKey(const Key('loan-your-records')), findsNothing);
    final ledgers = (await tester.runAsync(() => readLoanSubLedgers(db)))!;
    expect(ledgers.owed(1), 1200000);
    final corrections = await tester.runAsync(
      () =>
          (db.select(db.journalEntries)..where(
                (e) => e.sourceKind.equalsValue(JournalSource.loanCorrection),
              ))
              .get(),
    );
    expect(corrections, hasLength(1));
  });

  testWidgets("No: the lender's 12,000 stays, with the records beside it", (
    tester,
  ) async {
    await tester.runAsync(kcbLoan);
    await openLoan(tester);

    await tester.tap(find.byKey(const Key('loan-gap-no')));
    await settle(tester);

    expect(find.text('Repaid outside messages?'), findsNothing);
    expect(find.text('KES 12,000'), findsOneWidget);
    expect(find.text('Your records: KES 17,500'), findsOneWidget);
  });
}
