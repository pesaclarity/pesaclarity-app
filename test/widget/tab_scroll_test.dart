import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/features/home/presentation/add_menu.dart';
import 'package:pesaclarity/src/routing/app_shell.dart';

import '../helpers/test_app.dart';

/// Ledger: the top bar stays over a tab's list as it scrolls, and the tab
/// bar goes small while the list moves on.
void main() {
  double barHeight(WidgetTester tester) =>
      tester.getSize(find.byType(PillNavigationBar)).height;

  double tabNameOpacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.ancestor(
          of: find.byKey(const Key('collapsed-tab-title')),
          matching: find.byType(AnimatedOpacity),
        ),
      )
      .opacity;

  Future<void> drag(WidgetTester tester, double dy) async {
    await tester.drag(find.byType(ListView).first, Offset(0, dy));
    await tester.pumpAndSettle();
  }

  testAppWidgets('the top bar stays and the tab bar goes small', (
    tester,
  ) async {
    await pumpApp(tester, db: openTestDatabase());
    await finishOnboarding(tester);

    final space = find.byKey(const Key('home-space'));
    expect(space, findsOneWidget);
    final top = tester.getTopLeft(space).dy;
    expect(barHeight(tester), PillNavigationBar.height);
    expect(tabNameOpacity(tester), 0);

    await drag(tester, -120);
    // Still where it was, now with the tab's name.
    expect(tester.getTopLeft(space).dy, top);
    expect(tabNameOpacity(tester), 1);
    expect(barHeight(tester), PillNavigationBar.compactHeight);
    expect(
      tester.getSize(find.byKey(const Key('home-add'))).height,
      MainAddButton.compactSize,
    );

    // Back up a little: the tab bar is full again.
    await drag(tester, 40);
    expect(barHeight(tester), PillNavigationBar.height);

    // At the top, the space's name again.
    await drag(tester, 600);
    expect(tabNameOpacity(tester), 0);
  });

  testAppWidgets('with Reduce Motion the tab bar stays full', (tester) async {
    await pumpApp(tester, db: openTestDatabase());
    await finishOnboarding(tester);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpAndSettle();

    await drag(tester, -120);
    expect(barHeight(tester), PillNavigationBar.height);
  });

  testAppWidgets('a pushed screen has its own bar, not the top bar', (
    tester,
  ) async {
    await pumpApp(tester, db: openTestDatabase());
    await finishOnboarding(tester);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);
    expect(find.byKey(const Key('home-space')), findsNothing);
  });
}
