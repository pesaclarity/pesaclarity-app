// The consulting timesheet and a new entry (mockups 10 and 11) with
// synthetic data, for the accessibility check. Not marketing screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/consulting/presentation/timesheet_screen.dart';

import '../features/consulting/timesheet_test.dart' show sampleWeek;
import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  final now = DateTime.utc(2026, 12, 1, 9);
  for (final month in [false, true]) {
    screenshot(month ? 'consulting-month' : 'consulting-timesheet', (
      tester,
    ) async {
      final db = openTestDatabase();
      await sampleWeek(tester, db, now);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => now),
          ],
          child: shotApp(TimesheetScreen(month: month)),
        ),
      );
      if (month) {
        await settleFrames(tester);
        await tester.tap(find.byKey(const Key('timesheet-back')));
      }
      await snap(tester);
      if (!month) {
        await tester.tap(find.byKey(const Key('timesheet-add')));
        await settleFrames(tester);
        await tester.enterText(find.byKey(const Key('entry-task')), 'Review');
        await tester.tap(find.byKey(const Key('entry-4h')));
        await snap(tester, variant: 'consulting-entry');
      }
    });
  }
}
