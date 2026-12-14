// Home's "Needs you" (mockup 01 A/B) on the synthetic balances scenario:
// money in to sort and a book balance that is off, each with its action;
// and the salary question, which files nothing until answered.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/features/home/presentation/needs_you_card.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';
import '../balances/balances_harness.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());

  testAppWidgets('lists what needs the person first, each with an action', (
    tester,
  ) async {
    await tester.runAsync(() => seedScenario(db));
    await pumpBalances(tester, db, AppRoutes.home);
    expect(find.byKey(const Key('home-needs-you')), findsOneWidget);
    expect(find.byKey(const Key('needs-you-sort')), findsOneWidget);
    expect(find.text('Book balance is off'), findsOneWidget);
    expect(find.byKey(const Key('needs-you-balance')), findsOneWidget);
    expect(find.byKey(const Key('home-all-sorted')), findsNothing);
    // It sits above Safe to spend.
    expect(
      tester.getTopLeft(find.byKey(const Key('home-needs-you'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const Key('home-safe'))).dy),
    );
  });

  testAppWidgets('yes files the money in as salary; nothing before', (
    tester,
  ) async {
    late int tx;
    await tester.runAsync(() async {
      final account = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Example Bank',
              type: AccountType.bank,
              openingDate: eat(2026, 11, 1, 0),
            ),
          );
      tx = await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: account,
              occurredAt: eat(2026, 11, 28, 9),
              amountMinor: kes(142300),
              direction: TransactionDirection.inflow,
              source: TransactionSource.sms,
              counterpartyName: const Value('Example Employer Ltd'),
            ),
          );
    });
    final entry = LedgerEntry(
      id: tx,
      accountId: 1,
      occurredAt: eat(2026, 11, 28, 9),
      amountMinor: kes(142300),
      direction: TransactionDirection.inflow,
      kind: TransactionKind.bank,
      counterpartyName: 'Example Employer Ltd',
    );
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: ConfirmSalarySheet(entry)),
        ),
      ),
    );
    await settleFrames(tester);
    expect(find.text('Is this your salary?'), findsOneWidget);
    expect(find.textContaining('Example Employer Ltd'), findsOneWidget);
    Future<int?> filed() async => (await tester.runAsync(
      () => (db.select(
        db.transactions,
      )..where((t) => t.id.equals(tx))).getSingle(),
    ))!.categoryOverrideId;
    expect(await filed(), isNull, reason: 'not used until confirmed');
    await tester.tap(find.byKey(const Key('salary-yes')));
    await settleFrames(tester);
    final salary = await tester.runAsync(
      () => (db.select(
        db.categories,
      )..where((c) => c.key.equals('salary'))).getSingle(),
    );
    expect(await filed(), salary!.id);
  });
}
