// Reimbursable expenses (mockup 13) with synthetic data, for the
// accessibility check. Not marketing screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/consulting/presentation/expenses_screen.dart';

import '../features/consulting/expenses_test.dart' show sampleExpense;
import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  final now = DateTime.utc(2026, 11, 20, 9);
  screenshot('consulting-expenses', (tester) async {
    final db = openTestDatabase();
    await sampleExpense(tester, db, now);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: shotApp(const ExpensesScreen()),
      ),
    );
    await snap(tester);
    await tester.tap(find.text('Lakeside Cloud Ltd'));
    await settleFrames(tester);
    await tester.enterText(find.byKey(const Key('approve-amount')), '109.86');
    await tester.tap(find.byKey(const Key('basis-on_behalf')));
    await tester.pump();
    await snap(tester, variant: 'consulting-expense-approve');
  });
}
