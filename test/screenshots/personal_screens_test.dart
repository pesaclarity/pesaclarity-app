// Personal screens for the marketing screenshots: a made-up salaried
// person's months, drawn by the app's own widgets (README, Screenshots).
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/budget/usual_spending_safe.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/activity/presentation/activity_screen.dart';
import 'package:pesaclarity/src/features/currency/application/currency_controller.dart';
import 'package:pesaclarity/src/features/debts/presentation/debts_screen.dart';
import 'package:pesaclarity/src/features/goals/presentation/goals_screen.dart';
import 'package:pesaclarity/src/features/home/application/home_safe_provider.dart';
import 'package:pesaclarity/src/features/home/presentation/home_screen.dart';
import 'package:pesaclarity/src/features/home/presentation/things_to_sort_screen.dart';
import 'package:pesaclarity/src/features/insights/presentation/insights_screen.dart';
import 'package:pesaclarity/src/features/plan/presentation/plan_screen.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/routing/app_shell.dart';
import 'package:pesaclarity/src/shared/widgets/glass.dart';

import '../helpers/fake_app_lock.dart';
import '../helpers/test_app.dart';
import 'harness.dart';
import 'personal_records.dart';

/// [screen] in the personal tab bar; over [root] when given.
Widget _shell(Widget screen, int tab, {Widget? root, bool compact = false}) =>
    tabShell(
      screen,
      tabs: personalTabs,
      index: tab,
      root: root,
      compact: compact,
    );

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  bool seed = true,
  List<Override> overrides = const [],
}) async {
  final db = openTestDatabase();
  if (seed) await tester.runAsync(() => PersonalRecords(db).seed());
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => personalNow),
        deviceRegionProvider.overrideWithValue('KE'),
        activeSpaceProvider.overrideWithValue(Space.personal),
        ...appLockOverrides(),
        ...overrides,
      ],
      child: shotApp(home),
    ),
  );
  await settleFrames(tester);
  await tester.pumpAndSettle();
}

void main() {
  screenshot('home', (tester) async {
    await _pump(tester, _shell(const HomeScreen(), 0));
    await snap(tester);
  });

  // No day-to-day budget: Safe to spend from usual spending, opened to its
  // lines (owner's decision, 26 December 2026).
  screenshot('home-usual-spending', (tester) async {
    await _pump(
      tester,
      _shell(const HomeScreen(), 0),
      overrides: [
        homeSafeProvider.overrideWithValue(
          const HomeSafe(
            usual: UsualSpendingSafe(
              usualDayMinor: 120000,
              days: 30,
              onHandMinor: 5000000,
              spentTodayMinor: 50000,
            ),
          ),
        ),
      ],
    );
    await tester.tap(find.byKey(const Key('home-safe')));
    await tester.pumpAndSettle();
    await snap(tester);
  });

  // Scrolled on: the top bar stays, with the tab's name, and the tab bar
  // is small.
  screenshot('home-scrolled', (tester) async {
    await _pump(tester, _shell(const HomeScreen(), 0, compact: true));
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    await snap(tester);
  });

  // Ledger, Glass look: the list runs on under a blurred tab bar.
  screenshot('home-glass', (tester) async {
    await _pump(
      tester,
      GlassScope(
        on: true,
        child: tabShell(
          const HomeScreen(),
          tabs: personalTabs,
          index: 0,
          glass: true,
        ),
      ),
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, -120));
    await tester.pumpAndSettle();
    await snap(tester);
  });

  // Home's list of things to sort, opened from its row (fx-12c).
  screenshot('home-things-to-sort', (tester) async {
    await _pump(
      tester,
      _shell(const ThingsToSortScreen(), 0, root: const HomeScreen()),
    );
    await snap(tester);
  });

  // Home before anything is read (fx-12d).
  screenshot('home-new-user', (tester) async {
    await _pump(tester, _shell(const HomeScreen(), 0), seed: false);
    await snap(tester);
  });

  screenshot('activity', (tester) async {
    await _pump(tester, _shell(const ActivityScreen(), 1));
    await snap(tester);
  });

  screenshot('plan', (tester) async {
    await _pump(tester, _shell(const PlanScreen(), 2));
    await snap(tester);
  });

  screenshot('goals', (tester) async {
    await _pump(tester, _shell(const GoalsScreen(), 3));
    await snap(tester);
  });

  screenshot('debts', (tester) async {
    await _pump(
      tester,
      _shell(const DebtsScreen(), 3, root: const GoalsScreen()),
    );
    // Three steps along the what-if slider, scrolled into view first.
    await tester.dragUntilVisible(
      find.byType(Slider),
      find.byType(Scrollable).first,
      const Offset(0, -200),
    );
    await tester.pumpAndSettle();
    final slider = tester.getRect(find.byType(Slider));
    await tester.tapAt(
      Offset(slider.left + 24 + (slider.width - 48) * 0.15, slider.center.dy),
    );
    await tester.pumpAndSettle();
    await snap(tester);
  });

  screenshot('insights', (tester) async {
    await _pump(tester, _shell(const InsightsScreen(), 4));
    await snap(tester);
  });

  // Insights stepped back a month: the figures about now step aside.
  screenshot('insights-past-month', (tester) async {
    await _pump(tester, _shell(const InsightsScreen(), 4));
    await tester.tap(find.byKey(const Key('look-back-previous')));
    await tester.pumpAndSettle();
    await snap(tester);
  });
}
