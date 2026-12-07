// Balances and the first-scan question for banks whose messages carry no
// balance. Made-up data only.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/onboarding/presentation/bank_balances_screen.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';
import 'balances_harness.dart';
import 'bank_balances_seed.dart';

void main() {
  late AppDatabase db;
  late SeededBanks ids;

  setUp(() async {
    db = openTestDatabase();
    ids = await seedBanks(db);
  });

  testAppWidgets('Balances: a bank nobody set is Unknown with Set it, never '
      'a negative, and the total says it leaves it out', (tester) async {
    final c = await pumpBalances(
      tester,
      db,
      AppRoutes.balances,
      size: const Size(1000, 8000),
    );
    expect(find.byKey(Key('balance-unknown-${ids.kcb}')), findsOneWidget);
    expect(find.byKey(Key('balance-set-it-${ids.kcb}')), findsOneWidget);
    expect(find.textContaining('-12,000'), findsNothing);
    expect(
      find.textContaining('Leaves out 1 bank with no balance yet'),
      findsOneWidget,
    );
    // Co-op: 18,450 set, and 5,000 from M-Pesa waiting for its message.
    expect(find.text("Waiting for bank's message"), findsOneWidget);
    final o = (await tester.runAsync(
      () => c.read(balancesOverviewProvider.future),
    ))!;
    expect(o.byId(ids.coop)!.heldMinor, 2345000);
    expect(o.totalMinor('KES'), 321000 + 2345000);

    // Still right? for Co-op, set over a month ago.
    expect(find.byKey(Key('still-right-${ids.coop}')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('still-right-yes')));
    await tester.tap(find.byKey(const Key('still-right-yes')));
    await settle(tester);
    expect(find.byKey(Key('still-right-${ids.coop}')), findsNothing);
  });

  testAppWidgets('Balances asks once for a bank that appeared since, and '
      'Set it works back from what is typed', (tester) async {
    await pumpBalances(
      tester,
      db,
      AppRoutes.balances,
      size: const Size(1000, 8000),
    );
    expect(find.text("What's in KCB ·1234 today?"), findsOneWidget);
    await tester.enterText(
      find.descendant(
        of: find.byKey(Key('bank-today-${ids.kcb}')),
        matching: find.byType(TextField),
      ),
      '52300',
    );
    await tester.tap(find.byKey(const Key('banks-today-save')));
    await settle(tester);
    expect(find.text("What's in KCB ·1234 today?"), findsNothing);
    expect(find.byKey(Key('balance-unknown-${ids.kcb}')), findsNothing);
    expect(find.text('52,300'), findsOneWidget);
  });

  testAppWidgets('Set it on an unknown bank asks for today and says the '
      'history stays', (tester) async {
    await pumpBalances(
      tester,
      db,
      AppRoutes.balances,
      size: const Size(1000, 8000),
    );
    await tester.tap(find.byKey(const Key('banks-today-skip')));
    await settle(tester);
    await tester.tap(find.byKey(Key('balance-set-it-${ids.kcb}')));
    await settle(tester);
    expect(find.text('KCB ·1234 today'), findsOneWidget);
    expect(
      find.text(
        "We'll work back through 2 transactions from here. Your history "
        "won't change.",
      ),
      findsOneWidget,
    );
  });

  testAppWidgets('After the first scan: only the banks with no balance, '
      'then on to the first insight', (tester) async {
    final router = GoRouter(
      initialLocation: AppRoutes.onboardingBankBalances,
      routes: [
        GoRoute(
          path: AppRoutes.onboardingBankBalances,
          builder: (_, _) => const BankBalancesScreen(),
        ),
        GoRoute(
          path: AppRoutes.onboardingFirstInsight,
          builder: (_, _) => const Scaffold(body: Text('First insight')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => scenarioNow),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await settle(tester);
    expect(find.text("What's in these today?"), findsOneWidget);
    expect(find.text('KCB ·1234'), findsOneWidget);
    // Co-op has a balance set, M-Pesa prints its own.
    expect(find.text('Co-op ·7890'), findsNothing);
    expect(find.text('M-Pesa'), findsNothing);
    await tester.tap(find.byKey(const Key('banks-today-skip')));
    await settle(tester);
    expect(find.text('First insight'), findsOneWidget);
  });
}
