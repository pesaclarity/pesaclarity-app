// Personal's tab bar holds the round add button at its exact centre:
// Home, Activity | Add | Plan, Goals, Insights. A business keeps the add
// button beside the bar on the right. Owner decision (23 Dec 2026): the
// centred Add, inside the bar, in Personal only.
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/repositories/onboarding_repository.dart';
import 'package:pesaclarity/src/domain/goals/savings_goal.dart';
import 'package:pesaclarity/src/domain/look/look_settings.dart';
import 'package:pesaclarity/src/domain/spaces/business_setup.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/home/presentation/add_menu.dart';
import 'package:pesaclarity/src/features/insights/application/patterns_providers.dart';
import 'package:pesaclarity/src/features/look/application/look_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/business_setup_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/routing/app_router.dart';
import 'package:pesaclarity/src/routing/app_shell.dart';
import 'package:pesaclarity/src/shared/widgets/glass.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../helpers/app_fonts.dart';
import '../helpers/test_app.dart';

const _shop = Space(id: 'shop', name: 'Corner Shop', kind: SpaceKind.business);

class _Products extends BusinessSetupController {
  @override
  Future<BusinessSetup> build() async =>
      const BusinessSetup(sells: BusinessSells.products);
}

/// The open space, switched once the app has settled in Personal.
final _openSpace = NotifierProvider<_OpenSpace, Space>(_OpenSpace.new);

class _OpenSpace extends Notifier<Space> {
  @override
  Space build() => Space.personal;

  void open(Space space) => state = space;
}

final _add = find.byKey(const Key('home-add'));
final _bar = find.byType(PillNavigationBar);

Finder _tab(String label) =>
    find.descendant(of: _bar, matching: find.text(label));

/// The whole app at Home in Personal, set up, on a phone [width] wide.
Future<void> _pumpShell(
  WidgetTester tester, {
  bool glass = false,
  bool iPhone = false,
  double width = 360,
}) async {
  if (iPhone) {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    // The home indicator's space at the foot.
    const padding = FakeViewPadding(bottom: 34 * 3);
    tester.view
      ..padding = padding
      ..viewPadding = padding;
  }
  tester.view
    ..physicalSize = Size(width * 3, 800 * 3)
    ..devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final db = openTestDatabase();
  await tester.runAsync(() => DriftOnboardingRepository(db).markComplete());
  await pumpApp(
    tester,
    db: db,
    overrides: [
      launchGateProvider.overrideWithValue(const AsyncData(true)),
      activeSpaceProvider.overrideWith((ref) => ref.watch(_openSpace)),
      businessSetupProvider.overrideWith(_Products.new),
      leadGoalProvider.overrideWith(
        (ref) async =>
            SavingsGoal(id: 1, name: 'Emergency fund', targetMinor: 5000000),
      ),
      if (glass)
        currentLookProvider.overrideWithValue(
          const LookSettings(surface: SurfaceLook.glass),
        ),
    ],
  );
}

Future<void> _openShop(WidgetTester tester) async {
  ProviderScope.containerOf(tester.element(find.byType(Navigator).first))
      .read(_openSpace.notifier)
      .open(_shop);
  await tester.pumpAndSettle();
}

/// Personal's layout, checked by where things are drawn: Add at the bar's
/// centre and inside it, Home and Activity sharing the left half evenly,
/// Plan, Goals and Insights the right half.
void _expectCentred(WidgetTester tester) {
  final bar = tester.getRect(_bar);
  final add = tester.getRect(_add);
  expect((add.center.dx - bar.center.dx).abs(), lessThanOrEqualTo(1));
  expect(bar.intersect(add), add, reason: 'Add inside the bar');
  expect((add.center.dy - bar.center.dy).abs(), lessThanOrEqualTo(1));
  final side = (bar.width - PillNavigationBar.centreWidth) / 2;
  final centres = [
    for (final label in ['Home', 'Activity', 'Plan', 'Goals', 'Insights'])
      tester.getCenter(_tab(label)).dx - bar.left,
  ];
  // Two tabs over the left half, three over the right: each in the middle
  // of its equal share.
  final expected = [
    side / 4,
    side * 3 / 4,
    for (var i = 0; i < 3; i++)
      side + PillNavigationBar.centreWidth + side * (2 * i + 1) / 6,
  ];
  for (var i = 0; i < 5; i++) {
    expect(centres[i], closeTo(expected[i], 1), reason: 'tab $i');
  }
  expect(centres[1], lessThan(add.left - bar.left));
  expect(centres[2], greaterThan(add.right - bar.left));
}

void main() {
  setUpAll(loadAppFonts);

  for (final glass in [false, true]) {
    final look = glass ? 'Glass' : 'Classic';

    testAppWidgets('$look, Personal: Add sits at the bar\'s centre', (
      tester,
    ) async {
      await _pumpShell(tester, glass: glass);
      expect(tester.widget<PillNavigationBar>(_bar).glass, glass);
      expect(tester.widget<PillNavigationBar>(_bar).centre, isNotNull);
      _expectCentred(tester);
      // The bar now spans the space beside its 12-wide side margins, and
      // the goal bar above lines up with it.
      final bar = tester.getRect(_bar);
      expect(bar.left, 12);
      expect(bar.right, 360 - 12);
      final goal = tester.getRect(find.byKey(const Key('goal-mini-bar')));
      expect(goal.left, bar.left);
      expect(goal.right, bar.right);
      expect(goal.bottom, lessThanOrEqualTo(bar.top));
      expect(tester.getSize(_add), const Size.square(MainAddButton.size));
      expect(tester.takeException(), isNull);
    });
  }

  testAppWidgets('iPhone, Personal: Add sits at the bar\'s centre', (
    tester,
  ) async {
    await _pumpShell(tester, iPhone: true, width: 390);
    _expectCentred(tester);
    final bar = tester.getRect(_bar);
    expect(bar.left, PillNavigationBar.iPhoneInset);
    expect(bar.right, 390 - PillNavigationBar.iPhoneInset);
    expect(tester.takeException(), isNull);
  });

  testAppWidgets('small while a list scrolls on, Add stays at the centre', (
    tester,
  ) async {
    await _pumpShell(tester);
    await tester.drag(find.byType(ListView).first, const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(tester.getSize(_bar).height, PillNavigationBar.compactHeight);
    expect(tester.getSize(_add), const Size.square(MainAddButton.compactSize));
    _expectCentred(tester);
    expect(tester.takeException(), isNull);
  });

  testAppWidgets('Add opens the same menu, and tabs keep their routes', (
    tester,
  ) async {
    await _pumpShell(tester);
    final clicks = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') clicks.add(call.arguments);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.tap(_add);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('plus-close')), findsOneWidget);
    // It closes where it opened, at the bar's centre.
    expect(
      tester.getCenter(find.byKey(const Key('plus-close'))).dx,
      closeTo(tester.getRect(_bar).center.dx, 1),
    );
    await tester.tap(find.byKey(const Key('plus-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('plus-close')), findsNothing);

    // Plan is still the third tab and opens /plan, chosen in bold with a
    // selection click, as before.
    final router = GoRouter.of(tester.element(find.byType(Navigator).first));
    clicks.clear();
    await tester.tap(_tab('Plan'));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/plan');
    expect(clicks, ['HapticFeedbackType.selectionClick']);
    expect(
      tester.renderObject<RenderParagraph>(_tab('Plan')).text.style!.fontWeight,
      FontWeight.w700,
    );
    expect(
      tester.renderObject<RenderParagraph>(_tab('Home')).text.style!.fontWeight,
      FontWeight.w500,
    );
    await tester.tap(_tab('Activity'));
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/activity');
  });

  testAppWidgets('screen readers meet Add between Activity and Plan', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pumpShell(tester);
    final order = [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        node.label,
    ];
    final activity = order.indexOf('Activity, tab 2 of 5');
    final add = order.indexOf('Add or record');
    final plan = order.indexOf('Plan, tab 3 of 5');
    expect(activity, isNot(-1));
    expect(add, activity + 1, reason: '$order');
    expect(plan, add + 1, reason: '$order');
    expect(
      tester.getSemantics(_add),
      matchesSemantics(
        label: 'Add or record',
        tooltip: 'Add or record',
        isButton: true,
        hasTapAction: true,
      ),
    );
    final tap = tester.getSize(_add);
    expect(tap.width, greaterThanOrEqualTo(48));
    expect(tap.height, greaterThanOrEqualTo(48));
    handle.dispose();
  });

  testAppWidgets('a screen reader can open a tab and the Add menu', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pumpShell(tester);
    final router = GoRouter.of(tester.element(find.byType(Navigator).first));
    final owner = tester.binding.pipelineOwner.semanticsOwner!;
    owner.performAction(
      tester.getSemantics(_tab('Plan')).id,
      SemanticsAction.tap,
    );
    await tester.pumpAndSettle();
    expect(router.state.uri.path, '/plan');
    owner.performAction(tester.getSemantics(_add).id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-add')), findsOneWidget);
    expect(find.byType(ModalBarrier), findsWidgets);
    handle.dispose();
  });

  testAppWidgets('a business keeps Add beside the bar on the right', (
    tester,
  ) async {
    await _pumpShell(tester);
    await _openShop(tester);
    expect(_tab('Today'), findsOneWidget);
    expect(tester.widget<PillNavigationBar>(_bar).centre, isNull);
    final bar = tester.getRect(_bar);
    final add = tester.getRect(_add);
    expect(add.left, bar.right + 12);
    expect(add.right, 360 - 12);
    expect((add.center.dy - bar.center.dy).abs(), lessThanOrEqualTo(1));
    expect(find.descendant(of: _bar, matching: _add), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('larger text', () {
    // The bar on its own, as the shell lays it out on a phone [width]
    // wide, at [scale] times the text size.
    Future<void> pumpBar(
      WidgetTester tester, {
      required double width,
      required double scale,
      required bool compact,
      required bool glass,
    }) async {
      tester.view
        ..physicalSize = Size(width * 3, 800 * 3)
        ..devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light,
            builder: (context, child) => GlassScope(on: glass, child: child!),
            home: Scaffold(
              bottomNavigationBar: Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                child: TabBarWithAdd(
                  tabs: personalTabs,
                  selectedIndex: 4,
                  onSelected: (_) {},
                  centred: true,
                  glass: glass,
                  compact: compact,
                  add: MainAddButton(compact: compact),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final width in [360.0, 390.0]) {
      for (final scale in [1.0, 1.3, 1.5, 2.0]) {
        for (final compact in [false, true]) {
          for (final glass in [false, true]) {
            final name =
                '${width.toInt()} wide at ${scale}x'
                '${compact ? ', small' : ''}${glass ? ', Glass' : ''}';
            testWidgets('$name: nothing overflows or is cut', (tester) async {
              await pumpBar(
                tester,
                width: width,
                scale: scale,
                compact: compact,
                glass: glass,
              );
              expect(tester.takeException(), isNull);
              final bar = tester.getRect(_bar);
              final add = tester.getRect(_add);
              expect(
                (add.center.dx - bar.center.dx).abs(),
                lessThanOrEqualTo(1),
              );
              expect(add.width, greaterThanOrEqualTo(48));
              expect(add.height, greaterThanOrEqualTo(48));
              if (compact) return;
              // Every label whole, one size, and clear of Add.
              final labels = [
                for (final d in personalTabs)
                  tester.renderObject<RenderParagraph>(_tab(d.label)),
              ];
              final sizes = {
                for (final l in labels)
                  l.textScaler.scale(11).toStringAsFixed(2),
              };
              expect(sizes, hasLength(1), reason: 'labels drawn at $sizes');
              for (final (i, l) in labels.indexed) {
                expect(l.didExceedMaxLines, isFalse);
                expect(
                  l.size.width + 0.5,
                  greaterThanOrEqualTo(l.getMaxIntrinsicWidth(double.infinity)),
                );
                final rect = tester.getRect(_tab(personalTabs[i].label));
                expect(rect.overlaps(add), isFalse);
                expect(rect.left, greaterThanOrEqualTo(bar.left));
                expect(rect.right, lessThanOrEqualTo(bar.right));
              }
            });
          }
        }
      }
    }
  });
}
