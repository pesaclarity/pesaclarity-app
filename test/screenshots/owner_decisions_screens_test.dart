// Screens the owner approved on 23 Dec 2026, as built, with synthetic
// data, for the accessibility check: Plan's "Same payment?" while it is
// open, "Same repayment?" on a loan, and the Colour row on a bill and on
// a work entry. Not marketing screenshots.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/domain/plan/month_plan.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/time_entry_sheet.dart';
import 'package:pesaclarity/src/features/debts/presentation/loan_detail_screen.dart';
import 'package:pesaclarity/src/features/plan/presentation/plan_item_sheet.dart';
import 'package:pesaclarity/src/features/plan/presentation/plan_screen.dart';
import 'package:pesaclarity/src/routing/app_shell.dart' show personalTabs;

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';
import 'harness.dart';
import 'personal_review_screens_test.dart' show seedRent;

final _planNow = eat(2026, 12, 5, 9);

Widget _scope(AppDatabase db, DateTime now, Widget app) => ProviderScope(
  overrides: [
    appDatabaseProvider.overrideWithValue(db),
    clockProvider.overrideWithValue(() => now),
  ],
  child: app,
);

/// Rent 32,000 marked paid on 1 Dec and a 32,000 send on 3 Dec guessed
/// as rent: Plan scrolled to its open question.
Future<void> showSamePayment(
  WidgetTester tester,
  Widget Function(Widget) app,
) async {
  final db = openTestDatabase();
  await tester.runAsync(() async {
    await seedRent(db);
    final rent = await db.select(db.recurring).getSingle();
    await PlanPaymentsRepository(db, clock: () => _planNow).markPaid(
      recurringId: rent.id,
      dueOn: CalendarDate(2026, 12, 1),
      amountMinor: 3200000,
      paidOn: CalendarDate(2026, 12, 1),
    );
    final account = await db.select(db.accounts).getSingle();
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: account.id,
            occurredAt: eat(2026, 12, 3, 10),
            amountMinor: 3200000,
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.sent),
            source: TransactionSource.sms,
            autoCategoryId: Value(rent.categoryId),
          ),
        );
  });
  await tester.pumpWidget(
    _scope(
      db,
      _planNow,
      app(tabShell(const PlanScreen(), tabs: personalTabs, index: 2)),
    ),
  );
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await settleFrames(tester);
  await tester.scrollUntilVisible(
    find.text('Yes, same'),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.drag(find.byType(Scrollable).first, const Offset(0, -120));
  await settleFrames(tester);
}

/// A 100,000 Example Bank loan, 10,000 typed by hand on 3 Dec and a
/// 10,000 M-Pesa message on 4 Dec: the loan's screen.
Future<void> showSameRepayment(
  WidgetTester tester,
  Widget Function(Widget) app,
) async {
  final db = openTestDatabase();
  final id = (await tester.runAsync(() async {
    final debts = DriftDebtsRepository(db);
    final id = await debts.add(
      DebtsCompanion.insert(
        lender: 'Example Bank loan',
        type: DebtType.bankLoan,
        startingBalanceMinor: 10000000,
        annualRateBasisPoints: const Value(1300),
        minimumPaymentMinor: const Value(1000000),
      ),
    );
    await debts.recordPayment(id, eat(2026, 12, 3), 1000000);
    final mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: eat(2026, 1, 1, 0),
          ),
        );
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: eat(2026, 12, 4),
            amountMinor: 1000000,
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.sent),
            source: TransactionSource.sms,
            counterpartyName: const Value('EXAMPLE BANK'),
            debtId: Value(id),
          ),
        );
    return id;
  }))!;
  await tester.pumpWidget(
    _scope(db, eat(2026, 12, 10, 9), app(LoanDetailScreen(debtId: id))),
  );
  await settleFrames(tester);
}

/// Rent's sheet, green chosen, scrolled to its Colour row.
Future<void> showBillColour(
  WidgetTester tester,
  Widget Function(Widget) app,
) async {
  final db = openTestDatabase();
  final id = (await tester.runAsync(() async {
    await seedRent(db);
    return (await db.select(db.recurring).getSingle()).id;
  }))!;
  await tester.pumpWidget(
    _scope(
      db,
      _planNow,
      app(
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showPlanItemSheet(
                  context,
                  month: YearMonth(2026, 12),
                  line: PlanLine(
                    source: PlanLineSource.recurring,
                    sourceId: id,
                    name: 'Rent',
                    amountMinor: 3200000,
                    dueDate: CalendarDate(2026, 12, 1),
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await settleFrames(tester);
  await tester.tap(find.text('Open'));
  await settleFrames(tester);
  final green = find.byKey(const Key('colour-green'));
  await tester.ensureVisible(green);
  await settleFrames(tester);
  await tester.tap(green);
  await settleFrames(tester);
  await tester.ensureVisible(find.text('Save'));
  await settleFrames(tester);
}

/// A new entry for Northwind Sample: Data audit, 4h, purple chosen.
Future<void> showWorkColour(
  WidgetTester tester,
  Widget Function(Widget) app,
) async {
  final db = openTestDatabase();
  final now = DateTime.utc(2026, 12, 1, 9);
  final client = (await tester.runAsync(() async {
    final repo = ConsultingBillingRepository(db);
    final id = await repo.addClient(
      name: 'Northwind Sample',
      defaultCurrency: 'EUR',
      at: now,
    );
    await repo.addDayRate(
      clientId: id,
      amountMinor: 6000,
      currency: 'EUR',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: now,
    );
    return id;
  }))!;
  await tester.pumpWidget(
    _scope(
      db,
      now,
      app(
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showTimeEntrySheet(
                  context,
                  day: CalendarDate(2026, 12, 1),
                  clientId: client,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await settleFrames(tester);
  await tester.tap(find.text('Open'));
  await settleFrames(tester);
  await tester.enterText(find.byKey(const Key('entry-task')), 'Data audit');
  await tester.tap(find.byKey(const Key('entry-4h')));
  await settleFrames(tester);
  final purple = find.byKey(const Key('colour-purple'));
  await tester.ensureVisible(purple);
  await settleFrames(tester);
  await tester.tap(purple);
  await settleFrames(tester);
  // Back to the top, so no field is left cut off at the sheet's edge.
  tester
      .state<ScrollableState>(
        find.ancestor(of: purple, matching: find.byType(Scrollable)).first,
      )
      .position
      .jumpTo(0);
  await settleFrames(tester);
}

void main() {
  screenshot('plan-same-payment-open', (tester) async {
    await showSamePayment(tester, shotApp);
    await snap(tester);
  });
  screenshot('loan-same-repayment', (tester) async {
    await showSameRepayment(tester, shotApp);
    await snap(tester);
  });
  screenshot('plan-bill-colour', (tester) async {
    await showBillColour(tester, shotApp);
    await snap(tester);
  });
  screenshot('work-entry-colour', (tester) async {
    await showWorkColour(tester, shotApp);
    await snap(tester);
  });
}
