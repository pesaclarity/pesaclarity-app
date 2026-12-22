import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/domain/income/payday_rule.dart';
import 'package:pesaclarity/src/features/income/application/income_providers.dart';
import 'package:pesaclarity/src/features/income/presentation/payday_rule_screen.dart';

import '../helpers/test_app.dart';
import 'harness.dart';

/// Settings › Payday (mockup 27 B and C) with [rule] saved.
void _payday(String name, PaydayRule rule) => screenshot(name, (tester) async {
  final db = openTestDatabase();
  await tester.runAsync(
    () =>
        DriftAppSettingsRepository(db)
            .writeJson(PaydayRuleController.settingsKey, rule.toJson()),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 18, 9)),
      ],
      child: shotApp(const PaydayRuleScreen()),
    ),
  );
  await tester.pumpAndSettle();
  await snap(tester);
});

void main() {
  _payday('payday-date', const MonthlyDate(28));
  _payday('payday-window', const PayWindow(29, 5));
}
