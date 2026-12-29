// Phase 1, FZ-3 (screen 8): Debts shows Fuliza owed on each M-Pesa line,
// not only the last one read. Two lines: 1,010 on M-Pesa (drawn 1 Aug, no
// message since), 505 on M-Pesa 2 (drawn 15 Dec). Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/debts/application/debts_overview_provider.dart';
import 'package:pesaclarity/src/features/debts/presentation/debts_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../domain/fixtures.dart';
import '../helpers/goals_harness.dart' show settle;
import '../helpers/test_app.dart';

final _now = DateTime.utc(2026, 12, 20, 7);

void main() {
  late AppDatabase db;
  late int line1;
  late int line2;

  setUp(() async {
    db = openTestDatabase();
    Future<int> mpesa(String name) => db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 8),
            openingBalanceMinor: const Value(0),
          ),
        );
    Future<void> draw(int account, DateTime at, int shillings) async {
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: account,
              occurredAt: at,
              amountMinor: kes(shillings),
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
              occurredAt: at.add(const Duration(minutes: 1)),
              amountMinor: kes(shillings),
              direction: TransactionDirection.inflow,
              kind: const Value(TransactionKind.fulizaDraw),
              feeMinor: Value(kes(shillings) ~/ 100),
              owedAfterMinor: Value(kes(shillings) + kes(shillings) ~/ 100),
              source: TransactionSource.sms,
            ),
          );
    }

    line1 = await mpesa('M-Pesa');
    line2 = await mpesa('M-Pesa 2');
    await draw(line1, eat(2026, 8, 1, 9), 1000);
    await draw(line2, eat(2026, 12, 15, 9), 500);
  });
  tearDown(() => db.close());

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => _now),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('each line owing is its own Fuliza line', () async {
    final c = container();
    final sub = c.listen(debtsOverviewProvider.future, (_, _) {});
    addTearDown(sub.close);
    final overview = await sub.read();
    expect(
      [for (final l in overview.fulizaLines) (l.account.id, l.debt.owedMinor)],
      [(line1, kes(1010)), (line2, kes(505))],
    );
    expect(overview.fulizaLines[1].debt.drawnMinor, kes(500));
    expect(overview.fulizaLines[1].debt.chargesConfirmedMinor, kes(5));
  });

  testWidgets('Debts shows a card per line; the quiet one asks', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container(),
        child: MaterialApp(theme: AppTheme.light, home: const DebtsScreen()),
      ),
    );
    await settle(tester);
    expect(find.text('Fuliza · M-Pesa'), findsOneWidget);
    expect(find.text('Fuliza · M-Pesa 2'), findsOneWidget);
    expect(find.text('confirmed'), findsNWidgets(2));
    expect(find.byKey(Key('debts-fuliza-still-owed-$line1')), findsOneWidget);
    expect(find.byKey(Key('debts-fuliza-still-owed-$line2')), findsNothing);
  });
}
