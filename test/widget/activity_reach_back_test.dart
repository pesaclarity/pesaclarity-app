import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/categoriser/rule_categoriser.dart';
import 'package:pesaclarity/src/features/activity/presentation/activity_screen.dart';
import 'package:pesaclarity/src/features/categoriser/application/categoriser_providers.dart';
import 'package:pesaclarity/src/features/categoriser/data/model_store.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../helpers/test_app.dart';
import '../perf/synthetic_ledger.dart';

/// Someone whose transactions are all older than Activity's first 60 days
/// sees them, with a line saying so, instead of "No transactions yet".
void main() {
  Future<void> pumpActivity(
    WidgetTester tester,
    AppDatabase db,
    DateTime now,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          loadedCategoriserProvider.overrideWithValue(
            const AsyncData(
              LoadedCategoriser(RuleCategoriser(), ModelStatus.notInstalled),
            ),
          ),
        ],
        child: MaterialApp(theme: AppTheme.light, home: const ActivityScreen()),
      ),
    );
    await settleFrames(tester);
  }

  bool isRow(Widget w) => w.runtimeType.toString() == '_ActivityRow';
  final rows = find.byWidgetPredicate(isRow, skipOffstage: false);
  final note = find.text('Nothing in the last 60 days.');

  testAppWidgets('nothing in 60 days: opens on the latest transactions', (
    tester,
  ) async {
    final db = openTestDatabase();
    late SyntheticLedger ledger;
    await tester.runAsync(
      () async => ledger = await seedSyntheticLedger(db, count: 60),
    );
    await pumpActivity(tester, db, ledger.end.add(const Duration(days: 90)));

    expect(note, findsOneWidget);
    expect(rows, findsWidgets);
    expect(find.text('No transactions yet'), findsNothing);
  });

  testAppWidgets('transactions in the last 60 days: no line, as before', (
    tester,
  ) async {
    final db = openTestDatabase();
    late SyntheticLedger ledger;
    await tester.runAsync(
      () async => ledger = await seedSyntheticLedger(db, count: 60),
    );
    await pumpActivity(tester, db, ledger.end);

    expect(note, findsNothing);
    expect(rows, findsWidgets);
  });

  testAppWidgets('no transactions at all: still "No transactions yet"', (
    tester,
  ) async {
    await pumpActivity(tester, openTestDatabase(), DateTime(2026, 12, 26, 12));

    expect(find.text('No transactions yet'), findsOneWidget);
    expect(note, findsNothing);
  });
}
