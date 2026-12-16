// On iPhone the foot of the screen holds up to three things floating over
// a tab's list: the home indicator's safe area, the tab bar with its round
// button, and the goal bar or the Ask bar above them. Scrolled to its very
// end, every list's last item must sit wholly above the topmost of them.
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/repositories/onboarding_repository.dart';
import 'package:pesaclarity/src/domain/goals/savings_goal.dart';
import 'package:pesaclarity/src/domain/spaces/business_setup.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/ask/presentation/ask_entry.dart';
import 'package:pesaclarity/src/features/goals/presentation/goal_mini_bar.dart';
import 'package:pesaclarity/src/features/home/presentation/add_menu.dart';
import 'package:pesaclarity/src/features/insights/application/patterns_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/business_setup_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/routing/app_router.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';
import 'package:pesaclarity/src/routing/app_shell.dart';
import 'package:pesaclarity/src/theme/layout.dart';

import '../domain/fixtures.dart';
import '../features/balances/balances_harness.dart';
import '../helpers/test_app.dart';

/// An iPhone 13/14: 390 x 844 at 3x, status bar and home indicator.
const _size = Size(390, 844);
const _ratio = 3.0;
const _padding = FakeViewPadding(top: 47 * _ratio, bottom: 34 * _ratio);

const _shop = Space(id: 'shop', name: 'Corner Shop', kind: SpaceKind.business);

class _Products extends BusinessSetupController {
  @override
  Future<BusinessSetup> build() async =>
      const BusinessSetup(sells: BusinessSells.products);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
}

/// The top of the highest thing floating over the foot of the screen.
double _floatingTop(WidgetTester tester) {
  var top = _size.height;
  for (final finder in [
    find.byType(PillNavigationBar),
    find.byType(MainAddButton),
    find.byType(GoalMiniBar),
    find.byType(AskBar),
  ]) {
    for (final element in finder.evaluate()) {
      final box = element.renderObject! as RenderBox;
      if (!box.hasSize || box.size.height == 0) continue;
      // The Ask bar slides away as the list scrolls; gone, it covers nothing.
      final opacity = element
          .findAncestorWidgetOfExactType<AnimatedOpacity>()
          ?.opacity;
      if (finder.describeMatch(Plurality.one).contains('AskBar') &&
          opacity == 0) {
        continue;
      }
      final rect = tester.getRect(find.byWidget(element.widget).first);
      if (rect.top < top) top = rect.top;
    }
  }
  return top;
}

/// How far the Ask bar, at rest, reaches down behind the tab bar, the
/// round button or the goal bar (0 or less: clear of them).
double _askBehindBars(WidgetTester tester) {
  final ask = find.byType(AskBar);
  if (ask.evaluate().isEmpty) return double.negativeInfinity;
  var top = _size.height;
  for (final finder in [
    find.byType(PillNavigationBar),
    find.byType(MainAddButton),
    find.byType(GoalMiniBar),
  ]) {
    for (final element in finder.evaluate()) {
      final box = element.renderObject! as RenderBox;
      if (!box.hasSize || box.size.height == 0) continue;
      final t = box.localToGlobal(Offset.zero).dy;
      if (t < top) top = t;
    }
  }
  // Nor under the home indicator.
  top = top < _size.height - 34 ? top : _size.height - 34;
  return tester.getRect(ask.first).bottom - top;
}

/// The bottom of the last thing drawn in [list]'s content.
double _contentBottom(ScrollableState list) {
  var bottom = 0.0;
  void visit(RenderObject object) {
    if (object is RenderBox &&
        object.hasSize &&
        object.size.height > 0 &&
        (object is RenderParagraph ||
            object is RenderDecoratedBox ||
            object is RenderPhysicalModel ||
            object is RenderPhysicalShape ||
            object is RenderImage ||
            object is RenderCustomPaint)) {
      final b = object.localToGlobal(Offset(0, object.size.height)).dy;
      if (b > bottom) bottom = b;
    }
    object.visitChildren(visit);
  }

  list.context.findRenderObject()!.visitChildren(visit);
  return bottom;
}

/// The open tab's main list: the tallest vertical one on stage.
ScrollableState? _mainList(WidgetTester tester) {
  ScrollableState? best;
  for (final s in tester.stateList<ScrollableState>(find.byType(Scrollable))) {
    if (axisDirectionToAxis(s.axisDirection) != Axis.vertical) continue;
    if (!s.position.hasContentDimensions) continue;
    if (best == null ||
        s.position.viewportDimension > best.position.viewportDimension) {
      best = s;
    }
  }
  return best;
}

Future<void> _open(
  WidgetTester tester, {
  required Space space,
  required double textScale,
  required bool askBar,
}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  tester.view
    ..physicalSize = _size * _ratio
    ..devicePixelRatio = _ratio
    ..padding = _padding
    ..viewPadding = _padding;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final db = openTestDatabase();
  await tester.runAsync(() async {
    await seedScenario(db);
    await DriftOnboardingRepository(db).markComplete();
  });
  await pumpApp(
    tester,
    db: db,
    overrides: [
      launchGateProvider.overrideWithValue(const AsyncData(true)),
      clockProvider.overrideWithValue(() => scenarioNow),
      askBar ? askBarOn : askBarOff,
      activeSpaceProvider.overrideWith((ref) => ref.watch(_openSpace)),
      businessSetupProvider.overrideWith(_Products.new),
      leadGoalProvider.overrideWith(
        (ref) async =>
            SavingsGoal(id: 1, name: 'Emergency fund', targetMinor: kes(50000)),
      ),
    ],
  );
  await _settle(tester);
  if (space != Space.personal) {
    ProviderScope.containerOf(tester.element(find.byType(Navigator).first))
        .read(_openSpace.notifier)
        .open(space);
    await _settle(tester);
  }
}

/// The open space, set once the app has settled in Personal.
final _openSpace = NotifierProvider<_OpenSpace, Space>(_OpenSpace.new);

class _OpenSpace extends Notifier<Space> {
  @override
  Space build() => Space.personal;

  void open(Space space) => state = space;
}

/// The end padding of the list [_overlap] last measured.
double? _lastEndPadding;

/// Opens [path], scrolls its list to the very end and returns how far the
/// last item reaches below the floating bars (0 or less: clear of them).
Future<double> _overlap(
  WidgetTester tester,
  String path, {
  Object? extra,
}) async {
  GoRouter.of(tester.element(find.byType(Navigator).first))
      .go(path, extra: extra);
  await _settle(tester);
  // The Ask bar at rest counts too: it must not sit behind the tab bar.
  final ask = _askBehindBars(tester);
  final list = _mainList(tester);
  if (list == null) return ask;
  list.position.jumpTo(list.position.maxScrollExtent);
  await _settle(tester);
  final end = list.position.maxScrollExtent;
  list.position.jumpTo(end);
  await _settle(tester);
  final top = _floatingTop(tester);
  final viewport = list.context.findRenderObject()! as RenderBox;
  final viewportBottom = viewport
      .localToGlobal(Offset(0, viewport.size.height))
      .dy;
  // However short the list, the space left at its end must reach above
  // the bars, or a longer list would end under them.
  RenderSliverPadding? endPadding;
  RenderViewportBase? main;
  void visit(RenderObject o) {
    if (main != null) return;
    if (o is RenderViewportBase) {
      main = o;
      // Only the list's own padding, not that of a list inside it.
      o.visitChildren((c) {
        if (c is RenderSliverPadding) endPadding = c;
      });
      return;
    }
    o.visitChildren(visit);
  }

  viewport.visitChildren(visit);
  _lastEndPadding = endPadding?.resolvedPadding!.bottom;
  final padded = endPadding == null
      ? double.negativeInfinity
      : viewportBottom - endPadding!.resolvedPadding!.bottom - top;
  final drawn = _contentBottom(list) - top;
  return [padded, drawn, ask].reduce((a, b) => a > b ? a : b);
}

void main() {
  const personal = {
    'Home': AppRoutes.home,
    'Activity': AppRoutes.activity,
    'Plan': AppRoutes.plan,
    'Goals': AppRoutes.goals,
    'Insights': AppRoutes.insights,
    'Balances': AppRoutes.balances,
    'My accounts': AppRoutes.myAccounts,
    'Support': AppRoutes.support,
    'Profile': AppRoutes.profile,
    'Messages to check': AppRoutes.review,
    'Things to sort': AppRoutes.thingsToSort,
    'Spaces': AppRoutes.spaces,
    'Recently deleted': AppRoutes.recentlyDeleted,
  };
  const business = {
    'Today': AppRoutes.home,
    'Money': AppRoutes.money,
    'People': AppRoutes.people,
    'Stock': AppRoutes.stock,
    'Insights': AppRoutes.insights,
  };
  for (final askBar in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      for (final (space, screens) in [
        (Space.personal, personal),
        (_shop, business),
      ]) {
        testAppWidgets('on iPhone at ${scale}x text, Ask bar '
            '${askBar ? 'on' : 'off'}, ${space.name}\'s lists end '
            'clear of the floating bars', (tester) async {
          await _open(tester, space: space, textScale: scale, askBar: askBar);
          final covered = <String>[];
          final reserved = <String>[];
          for (final MapEntry(key: name, value: path) in screens.entries) {
            final overlap = await _overlap(tester, path);
            final scope = find.byType(AskBarScope);
            if (!askBar) {
              expect(find.byType(AskBar), findsNothing, reason: name);
              // Off, the list keeps no room for the bar: a tab's own end.
              if (scope.evaluate().isNotEmpty &&
                  _lastEndPadding != null &&
                  _lastEndPadding! >
                      Layout.tabEnd(tester.element(scope.first)) + 0.5) {
                reserved.add('$name: ${_lastEndPadding!.toStringAsFixed(1)}');
              }
            }
            // ignore: avoid_print
            print(
              '${space.name} ${scale}x $name: ${overlap.toStringAsFixed(1)}',
            );
            if (overlap > 0.5) {
              covered.add('$name by ${overlap.toStringAsFixed(1)}');
            }
          }
          await tester.pumpWidget(const SizedBox.shrink());
          expect(covered, isEmpty, reason: 'last item under the bars');
          expect(reserved, isEmpty, reason: 'room kept for a hidden Ask bar');
        });
      }
    }
  }
}
