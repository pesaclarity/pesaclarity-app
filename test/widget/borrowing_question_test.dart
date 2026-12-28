// Phase 1, NW-1 (mockup 7): "Is this one of your debts?" on Debts. Made-up
// money: an M-Pesa line and KES 30,000 in from EXAMPLE LENDER.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/debts/presentation/debts_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../helpers/goals_harness.dart' show settle;
import '../helpers/test_app.dart' show fieldLabelled;

/// 20 November 2026, 12:00 EAT.
final _now = DateTime.utc(2026, 11, 20, 9);

void main() {
  late AppDatabase db;
  late int money;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    final mpesa = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 8, 31, 21),
            openingBalanceMinor: const Value(1000000),
          ),
        );
    final loans = (await (db.select(
      db.categories,
    )..where((c) => c.key.equals('loan_repayment'))).getSingle()).id;
    money = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: mpesa,
            occurredAt: DateTime.utc(2026, 11, 3, 9),
            amountMinor: 3000000,
            direction: TransactionDirection.inflow,
            kind: const Value(TransactionKind.received),
            counterpartyName: const Value('EXAMPLE LENDER'),
            categoryOverrideId: Value(loans),
            source: TransactionSource.sms,
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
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
  }

  Future<int?> linkedDebt() async => (await (db.select(
    db.transactions,
  )..where((t) => t.id.equals(money))).getSingle()).debtId;

  Future<void> tapAnswer(WidgetTester tester, String suffix) async {
    final answer = find.byKey(Key('borrowing-$money-$suffix'));
    await tester.ensureVisible(answer);
    await tester.tap(answer);
    await settle(tester);
  }

  testWidgets("It's the debt: linked, and no longer asked", (tester) async {
    final chama = await db
        .into(db.debts)
        .insert(
          DebtsCompanion.insert(
            lender: 'Chama loan',
            type: DebtType.family,
            startingBalanceMinor: 3000000,
            isFormal: const Value(false),
          ),
        );
    await pump(tester);
    expect(find.text('Is this one of your debts?'), findsOneWidget);
    expect(find.textContaining('in from EXAMPLE LENDER · 3 Nov'), findsOne);
    expect(find.text('It’s the Chama loan'), findsOneWidget);

    await tapAnswer(tester, 'debt');
    expect(await linkedDebt(), chama);
    expect(find.text('Is this one of your debts?'), findsNothing);
  });

  testWidgets('with no debts, it is asked all the same; Not borrowed can be '
      'undone', (tester) async {
    await pump(tester);
    expect(find.text('Is this one of your debts?'), findsOneWidget);
    expect(find.byKey(Key('borrowing-$money-debt')), findsNothing);

    await tapAnswer(tester, 'no');
    expect(find.text('Is this one of your debts?'), findsNothing);
    expect(await linkedDebt(), isNull);

    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(find.text('Is this one of your debts?'), findsOneWidget);
  });

  testWidgets('A new debt: added at the money that came in, linked', (
    tester,
  ) async {
    await pump(tester);
    await tapAnswer(tester, 'new');
    expect(
      tester
          .widget<TextFormField>(fieldLabelled('Lender', type: TextFormField))
          .controller!
          .text,
      'EXAMPLE LENDER',
    );
    await tester.enterText(
      fieldLabelled('Lender', type: TextFormField),
      'Example Lender',
    );
    await tester.tap(find.byKey(const Key('borrowing-new-save')));
    await settle(tester);

    final debt = await db.select(db.debts).getSingle();
    expect(debt.lender, 'Example Lender');
    expect(debt.startingBalanceMinor, 3000000);
    expect(await linkedDebt(), debt.id);
    expect(find.text('Is this one of your debts?'), findsNothing);
  });
}
