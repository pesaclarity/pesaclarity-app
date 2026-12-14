// Personal Home's "Needs you" (mockup 01) and the balance check with its
// data health and loan check (mockup 03), on the synthetic balances
// scenario, for the accessibility check. Not marketing screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/reader/rule_reader.dart';
import 'package:pesaclarity/src/features/balances/presentation/balance_check_screen.dart';
import 'package:pesaclarity/src/features/balances/presentation/balances_screen.dart';
import 'package:pesaclarity/src/features/home/presentation/home_screen.dart';
import 'package:pesaclarity/src/features/review/application/review_providers.dart';

import '../domain/fixtures.dart';
import '../features/balances/balances_harness.dart';
import '../features/balances/gap_delete_test.dart' show seedCopy;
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
  // Mockup 03 B: the gap sheet with Add it and Delete per item.
  screenshot('personal-gap-items', (tester) async {
    final db = openTestDatabase();
    final (_, copy) = (await tester.runAsync(() => seedCopy(db)))!;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => eat(2026, 11, 9, 9)),
          messageReaderProvider.overrideWith(
            (ref) async => const RuleMessageReader(),
          ),
        ],
        child: shotApp(const BalanceCheckScreen()),
      ),
    );
    await settleFrames(tester);
    final card = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('gap-'),
    );
    await tester.ensureVisible(card.first);
    await settleFrames(tester);
    await tester.tap(card.first);
    await settleFrames(tester);
    await tester.ensureVisible(find.byKey(Key('gap-delete-$copy')));
    await snap(tester);
  });
}
