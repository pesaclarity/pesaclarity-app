// DB-1, DB-2, owner decision (23 Dec 2026): on the loan's screen, a
// repayment typed by hand and a message of the same amount on the same
// loan within three days are asked about: "Same repayment?". Link counts
// the payment once; Not the same keeps both and never asks about the pair
// again. Reading the question writes nothing (DB-17). Synthetic loan,
// account and amounts; figures by hand.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/ledger_answers.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/debts/application/hand_repayment_suggestions.dart';
import 'package:pesaclarity/src/features/debts/presentation/loan_detail_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

final _today = CalendarDate(2026, 12, 10);

/// A 100,000 Example Bank loan, 10,000 typed by hand on 3 Dec and, with
/// [message], a 10,000 M-Pesa repayment message on 4 Dec ([daysAway]
/// days after 3 Dec). The loan's id.
Future<int> _seed(
  AppDatabase db, {
  bool message = true,
  int daysAway = 1,
}) async {
  final debts = DriftDebtsRepository(db);
  final id = await debts.add(
    DebtsCompanion.insert(
      lender: 'Example Bank',
      type: DebtType.bankLoan,
      startingBalanceMinor: 10000000,
    ),
  );
  await debts.recordPayment(id, DateTime.utc(2026, 12, 3, 9), 1000000);
  if (message) {
    final mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026),
          ),
        );
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: DateTime.utc(2026, 12, 3 + daysAway, 9),
            amountMinor: 1000000,
            direction: TransactionDirection.outflow,
            kind: const Value(TransactionKind.sent),
            source: TransactionSource.sms,
            counterpartyName: const Value('EXAMPLE BANK'),
            debtId: Value(id),
          ),
        );
  }
  return id;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _pump(WidgetTester tester, AppDatabase db, int id) async {
  await tester.binding.setSurfaceSize(const Size(400, 2400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 10, 9)),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: LoanDetailScreen(debtId: id),
      ),
    ),
  );
  await _settle(tester);
}

Future<int> _owed(WidgetTester tester, AppDatabase db) async =>
    (await tester.runAsync(
      () => DriftDebtsRepository(db).debts(today: _today),
    ))!.single.balanceMinor;

const _body = 'KES 10,000 typed on 3 Dec · M-Pesa message 4 Dec';

void main() {
  testAppWidgets('Link counts the repayment once: 90,000 owed', (tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() => _seed(db)))!;
    // Two repayments until the person says otherwise: 100,000 - 20,000.
    expect(await _owed(tester, db), 8000000);
    await _pump(tester, db, id);

    expect(find.text('KES 80,000'), findsOneWidget);
    expect(find.text('Same repayment?'), findsOneWidget);
    expect(find.text(_body), findsOneWidget);
    // No icon beside the title; Link is outlined, as Record repayment is
    // the one filled button.
    final card = find.ancestor(
      of: find.text('Same repayment?'),
      matching: find.byType(Container),
    );
    expect(
      find.descendant(of: card.first, matching: find.byType(Icon)),
      findsNothing,
    );
    final link = find.widgetWithText(OutlinedButton, 'Link');
    expect(link, findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Not the same'), findsOneWidget);
    // Reading wrote nothing.
    final hand = (await tester.runAsync(
      () => db.select(db.loanPayments).getSingle(),
    ))!;
    expect(hand.transactionId, isNull);

    await tester.tap(link);
    await _settle(tester);

    expect(await _owed(tester, db), 9000000);
    expect(find.text('KES 90,000'), findsOneWidget);
    expect(find.text('Same repayment?'), findsNothing);
  });

  testAppWidgets('Not the same keeps both, 80,000 owed, and is not asked '
      'again', (tester) async {
    final db = openTestDatabase();
    final id = (await tester.runAsync(() => _seed(db)))!;
    await _pump(tester, db, id);

    await tester.tap(find.widgetWithText(TextButton, 'Not the same'));
    await _settle(tester);

    expect(find.text('Same repayment?'), findsNothing);
    expect(find.text('KES 80,000'), findsOneWidget);
    expect(await _owed(tester, db), 8000000);
    final hand = (await tester.runAsync(
      () => db.select(db.loanPayments).getSingle(),
    ))!;
    expect(hand.transactionId, isNull);
    final sms = (await tester.runAsync(
      () => db.select(db.transactions).getSingle(),
    ))!;
    // Kept in dismissed matches alone since version 116 (was: the
    // `debts.notSameRepayment` setting held the pair too).
    expect(
      await tester.runAsync(
        () => LedgerAnswers.dismissed(db, LedgerAnswers.handRepayment),
      ),
      [(hand.id, sms.id)],
    );
    expect(
      await tester.runAsync(
        () => DriftAppSettingsRepository(db).readJson(notSameRepaymentKey),
      ),
      isNull,
    );

    // Opened again: still not asked.
    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(tester, db, id);
    expect(find.text('Same repayment?'), findsNothing);
    expect(find.text('KES 80,000'), findsOneWidget);
  });

  for (final (name, message, daysAway) in [
    ('no message', false, 1),
    ('a message four days away', true, 4),
  ]) {
    testAppWidgets('no card with $name', (tester) async {
      final db = openTestDatabase();
      final id = (await tester.runAsync(
        () => _seed(db, message: message, daysAway: daysAway),
      ))!;
      await _pump(tester, db, id);
      expect(find.text('KES ${message ? '80,000' : '90,000'}'), findsOneWidget);
      expect(find.text('Same repayment?'), findsNothing);
    });
  }
}
