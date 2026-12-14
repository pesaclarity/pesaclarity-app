// The balance check's data health and what is not available yet (mockup
// 03), on the synthetic balances scenario: counted from the gaps, read
// only, and nothing offered that cannot be kept.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';

import '../../helpers/test_app.dart';
import 'balances_harness.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());

  testAppWidgets('data health counts the gaps; the loan check says not yet', (
    tester,
  ) async {
    await tester.runAsync(() => seedScenario(db));
    await pumpBalances(tester, db, AppRoutes.balanceCheck);
    Future<void> reach(Finder f) => tester.scrollUntilVisible(
      f,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await reach(find.byKey(const Key('balance-check-health')));
    expect(
      find.descendant(
        of: find.byKey(const Key('health-twice')),
        matching: find.text('1 found above'),
      ),
      findsOneWidget,
      reason: 'the M-Pesa payment from a message and a statement',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('health-transfers')),
        matching: find.text('None found'),
      ),
      findsOneWidget,
    );
    await reach(find.byKey(const Key('balance-check-not-yet')));
    expect(find.text('Loan check against the lender'), findsOneWidget);
    expect(find.textContaining('comes with the next data update'), findsOne);
    expect(find.text('Save adjustment'), findsNothing);
  });

  testAppWidgets('each account shows what waits for a category (02 A)', (
    tester,
  ) async {
    final ids = await tester.runAsync(() => seedScenario(db));
    await pumpBalances(tester, db, AppRoutes.balances);
    final tag = find.byKey(Key('to-sort-${ids!.mpesa}'));
    expect(tag, findsOneWidget);
    expect(
      find.descendant(of: tag, matching: find.textContaining('to sort')),
      findsOneWidget,
    );
    expect(find.byKey(Key('to-sort-${ids.cash}')), findsNothing);
    await tester.tap(find.byKey(Key('balance-account-${ids.mpesa}')));
    await settleFrames(tester);
    expect(find.byKey(const Key('account-to-sort')), findsOneWidget);
  });
}
