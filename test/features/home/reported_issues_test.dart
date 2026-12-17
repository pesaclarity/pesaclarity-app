// Reported issues (mockups 08 and 09, doc 10 §2): Safe to spend stays
// first; one banner below it for issues the person reported; Hide from
// Home keeps the issue open in Financial health; Resolved and Verified are
// shown apart; issues are stored per space in its own database. Synthetic.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/features/home/application/reported_issues_provider.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';

import '../../helpers/test_app.dart';
import '../balances/balances_harness.dart';

Finder _key(String k) => find.byKey(Key(k));

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());

  Future<void> wait(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await settle(tester);
  }

  testAppWidgets('report from Financial health, banner below Safe to spend, '
      'hide, resolve and reopen', (tester) async {
    await tester.runAsync(() => seedScenario(db));
    await pumpBalances(
      tester,
      db,
      AppRoutes.home,
      size: const Size(1000, 4000),
    );
    expect(_key('home-open-issues'), findsNothing);
    // The calculation opens in place from the lead figure.
    await tester.tap(_key('home-safe'));
    await settle(tester);
    expect(_key('home-calculation'), findsOneWidget);
    await tester.tap(_key('home-safe'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(_key('needs-you-report'));
    await tester.tap(_key('needs-you-report'));
    await settle(tester);
    expect(find.text('Issue'), findsOneWidget);
    expect(_key('issue-shown'), findsOneWidget);
    await tester.enterText(_key('issue-note'), 'Money out looks high');
    await tester.tap(_key('issue-report'));
    await wait(tester);

    // One banner, below Safe to spend.
    expect(_key('home-open-issues'), findsOneWidget);
    expect(find.text('1 issue open'), findsOneWidget);
    expect(
      tester.getTopLeft(_key('home-safe')).dy,
      lessThan(tester.getTopLeft(_key('home-open-issues')).dy),
    );
    final stored = await tester.runAsync(
      () => DriftAppSettingsRepository(db).readJson(reportedIssuesKey),
    );
    expect((stored!['issues']! as List).single, isA<Map<String, Object?>>());

    // Review: hide from Home keeps it open.
    await tester.tap(_key('home-open-issues'));
    await settle(tester);
    expect(find.text('Changes since report'), findsOneWidget);
    await tester.tap(_key('issue-hide'));
    await wait(tester);
    expect(find.text('Open · hidden from Home'), findsOneWidget);
    await tester.tap(_key('issue-resolve'));
    await wait(tester);
    expect(find.textContaining('Resolved by you'), findsOneWidget);
    expect(_key('issue-reopen'), findsOneWidget);
    await tester.tap(_key('issue-reopen'));
    await wait(tester);
    expect(find.text('Open'), findsWidgets);
  });

  testAppWidgets('a second open issue joins the same banner', (tester) async {
    await tester.runAsync(() => seedScenario(db));
    await pumpBalances(
      tester,
      db,
      AppRoutes.home,
      size: const Size(1000, 4000),
    );
    for (var i = 0; i < 2; i++) {
      await tester.ensureVisible(_key('needs-you-report'));
      await tester.tap(_key('needs-you-report'));
      await settle(tester);
      await tester.tap(_key('issue-report'));
      await wait(tester);
    }
    expect(_key('home-open-issues'), findsOneWidget);
    expect(find.text('2 issues open'), findsOneWidget);
  });

  testAppWidgets('the calculation lists its lines and opens Report issue', (
    tester,
  ) async {
    await tester.runAsync(() => seedScenario(db));
    await pumpBalances(tester, db, AppRoutes.calculation);
    expect(find.text('Calculation'), findsOneWidget);
    expect(_key('calculation-report'), findsOneWidget);
  });
}
