// Phase 1, NW-2: "Which account is this on?" on Debts. Two M-Pesa lines
// owe Fuliza and a Debts "Fuliza" could be either. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/debts/presentation/debts_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../domain/fixtures.dart';
import '../helpers/goals_harness.dart' show settle;
import '../helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 20, 7);

void main() {
  late AppDatabase db;
  late int line2;
  late int typed;

  setUp(() async {
    db = openTestDatabase();
    Future<int> mpesa(String name) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 12),
            openingBalanceMinor: const Value(0),
          ),
        );
    Future<void> fuliza(int account, int day) async {
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: account,
              occurredAt: eat(2026, 12, day, 9),
              amountMinor: kes(1000),
              direction: TransactionDirection.outflow,
              kind: const Value(TransactionKind.till),
              balanceAfterMinor: const Value(0),
              source: TransactionSource.sms,
            ),
          );
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: account,
              occurredAt: eat(2026, 12, day, 9, 1),
              amountMinor: kes(1000),
              direction: TransactionDirection.inflow,
              kind: const Value(TransactionKind.fulizaDraw),
              feeMinor: Value(kes(10)),
              owedAfterMinor: Value(kes(1010)),
              source: TransactionSource.sms,
            ),
          );
    }

    await fuliza(await mpesa('M-Pesa'), 10);
    line2 = await mpesa('M-Pesa 2');
    await fuliza(line2, 11);
    typed = await db
        .into(db.debts)
        .insert(
          DebtsCompanion.insert(
            lender: 'Fuliza',
            type: DebtType.fuliza,
            startingBalanceMinor: kes(1010),
          ),
        );
  });
  tearDown(() => db.close());

  testWidgets('choosing the line links the debt and the question goes', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(theme: AppTheme.light, home: const DebtsScreen()),
      ),
    );
    await settle(tester);
    expect(find.text('Which account is this on?'), findsOneWidget);

    final choice = find.byKey(Key('debt-account-$typed-$line2'));
    await tester.ensureVisible(choice);
    await tester.tap(choice);
    await settle(tester);
    final row = await (db.select(
      db.debts,
    )..where((d) => d.id.equals(typed))).getSingle();
    expect(row.accountId, line2);
    expect(find.text('Which account is this on?'), findsNothing);
  });
}
