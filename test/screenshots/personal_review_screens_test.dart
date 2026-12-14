// Personal Home's "Needs you" (mockup 01) and the balance check with its
// data health and loan check (mockup 03), on the synthetic balances
// scenario, for the accessibility check. Not marketing screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/reader/rule_reader.dart';
import 'package:pesaclarity/src/features/balances/presentation/balance_check_screen.dart';
import 'package:pesaclarity/src/features/balances/presentation/balances_screen.dart';
import 'package:pesaclarity/src/features/home/presentation/home_screen.dart';
import 'package:pesaclarity/src/features/review/application/review_providers.dart';

import '../features/balances/balances_harness.dart';
import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  screenshot('personal-needs-you', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedScenario(db));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => scenarioNow),
          messageReaderProvider.overrideWith(
            (ref) async => const RuleMessageReader(),
          ),
        ],
        child: shotApp(const HomeScreen()),
      ),
    );
    await snap(tester);
  });
  screenshot('personal-balance-check', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedScenario(db));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => scenarioNow),
          messageReaderProvider.overrideWith(
            (ref) async => const RuleMessageReader(),
          ),
        ],
        child: shotApp(const BalanceCheckScreen()),
      ),
    );
    await snap(tester);
    if (!checkAccessibility) {
      await snapFull(tester, variant: 'personal-balance-check');
    }
  });
  // Docs screenshot only. On this scenario the Balances rows already cut
  // "Said KES 50 · Yesterday" at 1.3x and 1.5x text without the 02 A tags
  // (doc 13 run 31); the accessibility sweep keeps Balances through
  // bank_balances_screens_test.dart until that is fixed.
  if (checkAccessibility) return;
  screenshot('personal-accounts-to-sort', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedScenario(db));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => scenarioNow),
          messageReaderProvider.overrideWith(
            (ref) async => const RuleMessageReader(),
          ),
        ],
        child: shotApp(const BalancesScreen()),
      ),
    );
    await snap(tester);
  });
}
