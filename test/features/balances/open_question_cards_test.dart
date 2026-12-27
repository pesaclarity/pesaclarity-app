// The Things to sort cards for SS-1 and FZ-1 (mockups approved 27 Dec
// 2026): each lists its question, opens its sheet, and goes once answered.
// Synthetic data.
import 'package:drift/drift.dart' hide Column, isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/balances/presentation/account_item_sheet.dart';
import 'package:pesaclarity/src/features/balances/presentation/fuliza_still_owed_sheet.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

Future<void> _pump(
  WidgetTester tester,
  AppDatabase db,
  DateTime now,
  Widget card,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: ListView(children: [card])),
      ),
    ),
  );
  await _settle(tester);
}

/// M-Pesa from 1 Aug, 2,020 Fuliza owed after a 1 Aug draw; a bank spends
/// on 2 Nov; no Fuliza message after 1 Aug.
Future<void> _seedFuliza(AppDatabase db) async {
  Future<int> account(String name, AccountType type, int opening) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          openingDate: eat(2026, 8, 1, 0),
          openingBalanceMinor: Value(kes(opening)),
        ),
      );
  final mpesa = await account('M-Pesa', AccountType.mpesa, 0);
  final bank = await account('Bank', AccountType.bank, 10000);
  Future<void> add(
    int on,
    DateTime at,
    int shillings,
    TransactionKind kind, {
    bool inflow = false,
    int fee = 0,
    int? balance,
    int? owed,
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: on,
          occurredAt: at,
          amountMinor: kes(shillings),
          direction: inflow
              ? TransactionDirection.inflow
              : TransactionDirection.outflow,
          kind: Value(kind),
          feeMinor: Value(kes(fee)),
          balanceAfterMinor: Value(balance == null ? null : kes(balance)),
          owedAfterMinor: Value(owed == null ? null : kes(owed)),
          source: TransactionSource.sms,
        ),
      );
  await add(
    mpesa,
    eat(2026, 8, 1, 9),
    2000,
    TransactionKind.received,
    inflow: true,
    balance: 2000,
  );
  await add(mpesa, eat(2026, 8, 1, 10), 3000, TransactionKind.till, balance: 0);
  await add(
    mpesa,
    eat(2026, 8, 1, 10, 1),
    2000,
    TransactionKind.fulizaDraw,
    inflow: true,
    fee: 20,
    owed: 2020,
  );
  await add(bank, eat(2026, 11, 2, 9), 1000, TransactionKind.bank);
}

void main() {
  testAppWidgets('KCB: 2,000 to explain; "The statement is right" closes it', (
    tester,
  ) async {
    final db = openTestDatabase();
    final typedAt = eat(2026, 12, 1, 0);
    final item = (await tester.runAsync(() async {
      final kcb = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'KCB',
              type: AccountType.bank,
              openingDate: eat(2026, 11, 1, 0),
            ),
          );
      final typed = await db
          .into(db.balanceObservations)
          .insert(
            BalanceObservationsCompanion.insert(
              accountId: Value(kcb),
              at: typedAt,
              balanceMinor: kes(50000),
              currency: 'KES',
              kind: 'typed',
              recordedAt: typedAt,
            ),
          );
      return db
          .into(db.reconciliationItems)
          .insert(
            ReconciliationItemsCompanion.insert(
              subjectKind: 'account',
              subjectId: kcb,
              toAt: typedAt,
              toObservationId: Value(typed),
              amountMinor: kes(2000),
              currency: 'KES',
              createdAt: typedAt,
            ),
          );
    }))!;
    await _pump(tester, db, eat(2026, 12, 2, 9), const AccountItemCards());

    await tester.tap(find.text('KCB: KES 2,000 to explain'));
    await _settle(tester);
    expect(find.text('KCB on 1 Dec'), findsOneWidget);
    expect(find.text('You said, 1 Dec'), findsOneWidget);
    expect(find.text('KES 50,000'), findsOneWidget);
    expect(find.text('KCB said, 1 Dec'), findsOneWidget);
    expect(find.text('KES 48,000'), findsOneWidget);
    expect(find.text('Not explained'), findsOneWidget);

    await tester.tap(find.byKey(const Key('account-item-statement-right')));
    await _settle(tester);

    expect(find.text('KCB: KES 2,000 to explain'), findsNothing);
    final row = (await tester.runAsync(
      () => (db.select(
        db.reconciliationItems,
      )..where((r) => r.id.equals(item))).getSingle(),
    ))!;
    expect(row.status, 'resolved');
    expect(row.resolution, 'correction');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(db.close);
  });

  testAppWidgets('Fuliza: still owed?; "Yes, still owed" closes it', (
    tester,
  ) async {
    final db = openTestDatabase();
    await tester.runAsync(() => _seedFuliza(db));
    await _pump(tester, db, eat(2026, 11, 3, 9), const FulizaStillOwedCard());

    expect(find.text('Fuliza: still owed?'), findsOneWidget);
    await tester.tap(find.text('Fuliza: still owed?'));
    await _settle(tester);
    expect(find.textContaining('Do you still owe Fuliza'), findsOneWidget);
    expect(find.textContaining('2,020?'), findsOneWidget);
    expect(find.text('Owed, as of 1 Aug'), findsOneWidget);

    await tester.tap(find.byKey(const Key('still-owed-yes')));
    await _settle(tester);
    expect(find.text('Fuliza: still owed?'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(db.close);
  });

  testAppWidgets('"I owe a different amount": 0 keeps "Fuliza: KES 2,020 to '
      'explain"', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => _seedFuliza(db));
    await _pump(
      tester,
      db,
      eat(2026, 11, 3, 9),
      const Column(children: [FulizaStillOwedCard(), AccountItemCards()]),
    );

    await tester.tap(find.text('Fuliza: still owed?'));
    await _settle(tester);
    await tester.tap(find.byKey(const Key('still-owed-different')));
    await _settle(tester);
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('still-owed-amount')),
        matching: find.byType(TextFormField),
      ),
      '0',
    );
    await tester.tap(find.byKey(const Key('still-owed-save')));
    await _settle(tester);

    expect(find.text('Fuliza: still owed?'), findsNothing);
    expect(find.text('Fuliza: KES 2,020 to explain'), findsOneWidget);
    await tester.tap(find.text('Fuliza: KES 2,020 to explain'));
    await _settle(tester);
    expect(find.text('Fuliza owed on 3 Nov'), findsOneWidget);
    expect(find.text('You said you owe'), findsOneWidget);
    expect(find.text('KES 0'), findsOneWidget);
    expect(find.text('Records count'), findsOneWidget);
    expect(find.text('KES 2,020'), findsNWidgets(2));
    expect(find.text('The records are right'), findsOneWidget);

    await tester.tap(find.byKey(const Key('account-item-leave')));
    await _settle(tester);
    expect(find.text('Fuliza: KES 2,020 to explain'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(db.close);
  });
}
