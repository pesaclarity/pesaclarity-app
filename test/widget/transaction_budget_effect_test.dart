import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/payees/presentation/transaction_sheet.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../features/plan/plan_screen_test.dart' as plan;
import '../helpers/test_app.dart';

void main() {
  Future<void> pumpSheet(WidgetTester tester, AppDatabase db, int id) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => plan.now),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(body: TransactionSheet(transactionId: id)),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }
  }

  Future<int> idOf(AppDatabase db, String key) async {
    final category = await plan.categoryId(db, key);
    final rows = await db.select(db.transactions).get();
    return rows.singleWhere((t) => t.categoryOverrideId == category).id;
  }

  testAppWidgets('money out shows what its budget has used and has left', (
    tester,
  ) async {
    final db = openTestDatabase();
    await tester.runAsync(() => plan.seedNovember(db));
    final transport = (await tester.runAsync(() => idOf(db, 'transport')))!;
    await pumpSheet(tester, db, transport);

    expect(find.text('Transport · 6,960 of 12,000'), findsOneWidget);
    expect(find.text('5,040 left'), findsOneWidget);
    expect(find.text('See in Plan'), findsOneWidget);
  });

  testAppWidgets('over its budget, it says by how much', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => plan.seedNovember(db));
    final eating = (await tester.runAsync(() => idOf(db, 'eating_out')))!;
    await pumpSheet(tester, db, eating);

    expect(find.text('Eating out · 6,420 of 5,000'), findsOneWidget);
    expect(find.text('Over by 1,420'), findsOneWidget);
  });

  testAppWidgets('a bill has no budget line', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => plan.seedNovember(db));
    final rent = (await tester.runAsync(() => idOf(db, 'rent')))!;
    await pumpSheet(tester, db, rent);

    expect(find.textContaining(' of 15,000'), findsNothing);
    expect(find.text('See in Plan'), findsNothing);
  });
}
