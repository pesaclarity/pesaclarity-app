import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/spaces/business_setup.dart';
import '../domain/spaces/space.dart';
import '../features/balances/application/balances_providers.dart';
import '../features/currency/application/currency_controller.dart';
import '../features/goals/presentation/goal_mini_bar.dart';
import '../features/home/presentation/add_menu.dart';
import '../features/home/presentation/ledger_header.dart';
import '../features/invoices/application/invoice_providers.dart';
import '../features/privacy/application/consent_controller.dart';
import '../features/privacy/presentation/policy_review_screen.dart';
import '../features/reminders/application/reminders_controller.dart';
import '../features/sales/application/pay_yourself.dart';
import '../features/sales/application/sales_providers.dart';
import '../features/sms/application/sms_capture_providers.dart';
import '../features/spaces/application/business_setup_providers.dart';
import '../features/spaces/application/spaces_providers.dart';
import '../features/spaces/presentation/money_repair_sheets.dart';
import '../features/split/application/split_providers.dart';
import '../features/wrapped/presentation/your_years_screen.dart';
import '../shared/accessibility.dart';
import '../shared/semantic_ids.dart';
import '../shared/widgets/glass.dart';
import '../shared/widgets/sections.dart';
import '../theme/pesa_colors.dart';
import 'tab_back.dart';

/// The shell's branches, in the order the router lists them.
enum ShellBranch {
  home,
  activity,
  plan,
  goals,
  insights,
  money,
  people,
  stock;

  /// The path of the branch's own screen, as in `AppRoutes`: `/home` and
  /// so on.
  String get root => '/$name';

  /// The title of the branch's own screen.
  String get title => '${name[0].toUpperCase()}${name.substring(1)}';
}

/// Personal's tabs, and those of every space without its own.
const personalTabs = [
  PillDestination(
    id: SemanticIds.navHome,
    branch: ShellBranch.home,
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
    label: 'Home',
  ),
  PillDestination(
    id: SemanticIds.navActivity,
    branch: ShellBranch.activity,
    icon: Icons.receipt_long_outlined,
    selectedIcon: Icons.receipt_long,
    label: 'Activity',
  ),
  PillDestination(
    id: SemanticIds.navPlan,
    branch: ShellBranch.plan,
    icon: Icons.calendar_month_outlined,
    selectedIcon: Icons.calendar_month,
    label: 'Plan',
  ),
  PillDestination(
    id: SemanticIds.navGoals,
    branch: ShellBranch.goals,
    icon: Icons.flag_outlined,
    selectedIcon: Icons.flag,
    label: 'Goals',
  ),
  PillDestination(
    id: SemanticIds.navInsights,
    branch: ShellBranch.insights,
    icon: Icons.insights_outlined,
    selectedIcon: Icons.insights,
    label: 'Insights',
  ),
];

/// A business's tabs.
const businessTabs = [
  PillDestination(
    id: SemanticIds.navHome,
    branch: ShellBranch.home,
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
    label: 'Today',
  ),
  PillDestination(
    id: SemanticIds.navMoney,
    branch: ShellBranch.money,
    icon: Icons.payments_outlined,
    selectedIcon: Icons.payments,
    label: 'Money',
  ),
  PillDestination(
    id: SemanticIds.navPeople,
    branch: ShellBranch.people,
    icon: Icons.people_outline,
    selectedIcon: Icons.people,
    label: 'People',
  ),
  PillDestination(
    id: SemanticIds.navStock,
    branch: ShellBranch.stock,
    icon: Icons.inventory_2_outlined,
    selectedIcon: Icons.inventory_2,
    label: 'Stock',
  ),
  PillDestination(
    id: SemanticIds.navInsights,
    branch: ShellBranch.insights,
    icon: Icons.insights_outlined,
    selectedIcon: Icons.insights,
    label: 'Insights',
  ),
];

/// A consulting (services) business's tabs: Home, Clients, Work,
/// Invoices and More (doc 03, decision 3). Each reuses a branch: Clients is
/// People, Work is Stock, Invoices is Money and More is Insights, and
/// [ForServices] picks the consulting screen there. Old paths keep working.
const serviceTabs = [
  PillDestination(
    id: SemanticIds.navHome,
    branch: ShellBranch.home,
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
    label: 'Home',
  ),
  PillDestination(
    id: SemanticIds.navPeople,
    branch: ShellBranch.people,
    icon: Icons.people_outline,
    selectedIcon: Icons.people,
    label: 'Clients',
  ),
  PillDestination(
    id: SemanticIds.navStock,
    branch: ShellBranch.stock,
    icon: Icons.schedule_outlined,
    selectedIcon: Icons.schedule,
    label: 'Work',
  ),
  PillDestination(
    id: SemanticIds.navMoney,
    branch: ShellBranch.money,
    icon: Icons.request_quote_outlined,
    selectedIcon: Icons.request_quote,
    label: 'Invoices',
  ),
  PillDestination(
    id: SemanticIds.navInsights,
    branch: ShellBranch.insights,
    icon: Icons.more_horiz,
    selectedIcon: Icons.more_horiz,
    label: 'More',
  ),
];

/// [services] for a business that sells only services, else [other]: the
/// screen a shared branch shows.
class ForServices extends ConsumerWidget {
  const ForServices({required this.services, required this.other, super.key});

  final Widget services;
  final Widget other;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sells = ref.watch(businessSetupProvider).value?.sells;
    return sells == BusinessSells.services ? services : other;
  }
}

/// The tabs for a space of [kind]; a business that sells only [services]
/// has clients.
List<PillDestination> tabsFor(SpaceKind kind, {bool services = false}) =>
    kind != SpaceKind.business
    ? personalTabs
    : services
    ? serviceTabs
    : businessTabs;

/// Which of [tabs] to show as current while [branch] is open: its own tab,
/// or the tab it opens from (a business's full Activity list opens from
/// Money, Lent and borrowed from People, and Plan falls back to Home). -1
/// when none fits.
int selectedTabOf(List<PillDestination> tabs, ShellBranch branch) {
  final own = tabs.indexWhere((t) => t.branch == branch);
  if (own >= 0) return own;
  final parent = switch (branch) {
    ShellBranch.activity => ShellBranch.money,
    ShellBranch.goals => ShellBranch.people,
    // A tab set without Plan shows Home rather than no tab.
    ShellBranch.plan => ShellBranch.home,
    _ => null,
  };
  return tabs.indexWhere((t) => t.branch == parent);
}

/// The tabbed shell with the floating pill navigation bar, on Android and
/// iPhone alike. A business gets its own tabs in the same bar. While it is
/// shown, new account messages flow into the ledger, reminders stay
/// scheduled, a business's sales meet their payment messages, and a newer
/// privacy policy is put up for review. The phone's back button follows
/// [TabBack].
class AppShell extends ConsumerStatefulWidget {
  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  late final TabBack _back;

  // Ledger: the tab bar goes small while the open tab's list moves on, and
  // back to full when it moves back, or nears its top or end. It starts
  // afresh on another tab or screen.
  String? _scrollKey;
  bool _compact = false;
  double? _lastPixels;
  double _travel = 0;

  /// How far a list moves in one direction before the tab bar follows.
  static const _turn = 6.0;

  /// Near the top or the end of a list, the tab bar is always full.
  static const _edge = 8.0;

  bool _onScroll(ScrollUpdateNotification n, {required bool still}) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical) return false;
    final context = n.context;
    // A tab's own screen has no app bar; a pushed screen does.
    if (context == null || Scaffold.maybeOf(context)?.widget.appBar != null) {
      return false;
    }
    final m = n.metrics;
    final pixels = m.pixels;
    // The move itself, so the first one after a reset counts too.
    final delta = n.scrollDelta ?? pixels - (_lastPixels ?? pixels);
    _lastPixels = pixels;
    // Distance travelled in the current direction.
    _travel = (delta >= 0) == (_travel >= 0) ? _travel + delta : delta;
    var compact = _compact;
    if (still ||
        pixels < _edge ||
        m.maxScrollExtent - pixels < _edge ||
        _travel < -_turn) {
      compact = false;
    } else if (_travel > _turn) {
      compact = true;
    }
    if (compact != _compact) setState(() => _compact = compact);
    return false;
  }

  @override
  void initState() {
    super.initState();
    _back = TabBack(GoRouter.of(context));
  }

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final navigationShell = widget.navigationShell;
    ref.listen(liveSmsCaptureProvider, (_, _) {});
    ref.listen(pairHistoryOnceProvider, (_, _) {});
    ref.listen(reminderSyncProvider, (_, _) {});
    ref.listen(ratesRefreshProvider, (_, _) {});
    ref.listen(saleMatcherProvider, (_, _) {});
    ref.listen(splitPartsPlacerProvider, (_, _) {});
    ref.listen(invoiceMatcherProvider, (_, _) {});
    ref.listen(personalPayMatcherProvider, (_, _) {});
    openYourYearOnce(context, ref);
    // Records from before money between spaces, put right once, and what
    // that changed (decision 0027, section 8).
    ref.listen(moneyRepairProvider, (_, next) {
      if (next case AsyncData(:final value)) {
        showMoneyRepair(context, ref, value);
      }
    });
    ref.listen(policyReviewProvider, (_, next) {
      // While reloading, value still holds the previous changes.
      if (next case AsyncData(value: final changes?)) {
        showPolicyReview(context, changes);
      }
    });
    final kind = ref.watch(activeSpaceProvider).kind;
    final tabs = tabsFor(
      kind,
      services:
          kind == SpaceKind.business &&
          ref.watch(businessSetupProvider).value?.sells ==
              BusinessSells.services,
    );
    // Another space starts back afresh; its tabs rebuild the shell.
    ref.listen(
      activeSpaceProvider.select((s) => s.id),
      (_, _) => _back.forget(),
    );
    final current = navigationShell.currentIndex;
    void select(int index) {
      // A note about the tab being left does not follow to the next one.
      ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
      if (tabs[index].branch.index != current) HapticFeedback.selectionClick();
      final branch = tabs[index].branch.index;
      setState(() => _back.tabTapped(branch, current: current));
      navigationShell.goBranch(branch, initialLocation: branch == current);
    }

    final iPhone = defaultTargetPlatform == TargetPlatform.iOS;
    // The bar is glass on iPhone, and on Android with the Glass look; the
    // content then runs on under it.
    final glass = iPhone || GlassScope.of(context);
    final selected = selectedTabOf(tabs, ShellBranch.values[current]);
    final still = reduceMotion(context);
    final route = GoRouterState.of(context).uri;
    final resetKey = '$current $route';
    if (_scrollKey != resetKey) {
      _scrollKey = resetKey;
      _compact = false;
      _lastPixels = null;
      _travel = 0;
    }
    // Only on a branch's own screen: a pushed one has its own bar.
    final branch = ShellBranch.values[current];
    final tabRoot = route.path == branch.root;
    // The tab's own name; a branch opened from another tab (a business's
    // Activity, from Money) has its own title.
    final tabName =
        tabs.where((t) => t.branch == branch).firstOrNull?.label ??
        branch.title;
    final compact = _compact && !still;
    final body = Stack(
      children: [
        // Every tab's title starts under the Ledger top bar, kept above the
        // list (TabBody).
        TabTopBar(
          bar: const LedgerTopBar(inList: true, ask: false),
          pinned: ({required scrolled, required titleGone}) => PinnedTopBar(
            scrolled: scrolled,
            child: LedgerTopBar(
              // Ask is on Home's bar only.
              ask: branch == ShellBranch.home,
              tab: tabName,
              showTab: titleGone,
            ),
          ),
          pinnedKey: '$tabName ${branch == ShellBranch.home}',
          child: navigationShell,
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: TabBarFade(
            // Under a glass bar the content runs on, so the fade reaches
            // the foot of the screen.
            extra: glass
                ? PillNavigationBar.height +
                      math.max(
                        MediaQuery.paddingOf(context).bottom,
                        iPhone
                            ? PillNavigationBar.iPhoneInset
                            : PillNavigationBar.androidInset,
                      )
                : 0,
          ),
        ),
      ],
    );
    final scaffold = Scaffold(
      extendBody: glass,
      body: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) => tabRoot ? _onScroll(n, still: still) : false,
        child: body,
      ),
      // The one main action sits in or beside the bar, never over the list.
      bottomNavigationBar: SafeArea(
        minimum: iPhone
            ? const EdgeInsets.fromLTRB(
                PillNavigationBar.iPhoneInset,
                0,
                PillNavigationBar.iPhoneInset,
                PillNavigationBar.iPhoneInset,
              )
            : const EdgeInsets.fromLTRB(
                12,
                0,
                12,
                PillNavigationBar.androidInset,
              ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // The goal being saved for, as a player shows what is playing.
            if (kind == SpaceKind.personal) const GoalMiniBar(),
            TabBarWithAdd(
              tabs: tabs,
              selectedIndex: selected,
              glass: glass,
              compact: compact,
              onSelected: select,
              // Personal: inside the bar at its centre. A business: beside
              // the bar on the right.
              centred: kind == SpaceKind.personal,
              add: MainAddButton(
                compact: compact,
                tab: branch.name,
                tabName: tabName,
              ),
            ),
          ],
        ),
      ),
    );
    return PopScope<Object?>(
      // Asked only once the open tab has nothing left to close. iPhone has
      // no back button, and its edge swipe stays as it was.
      canPop: iPhone || !_back.handles(current),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back.back(navigationShell);
      },
      child: scaffold,
    );
  }
}

/// The tab bar with the one main action, [add]. [centred] (Personal) puts
/// it inside the bar at its centre, the first half of the tabs to its left
/// and the rest to its right; otherwise (a business) it sits beside the bar
/// on the right. Always the full bar's height, so the screen above never
/// changes size as the bar goes small and back.
class TabBarWithAdd extends StatelessWidget {
  const TabBarWithAdd({
    required this.tabs,
    required this.selectedIndex,
    required this.onSelected,
    required this.add,
    this.centred = false,
    this.glass = false,
    this.compact = false,
    super.key,
  });

  final List<PillDestination> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget add;
  final bool centred;
  final bool glass;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final bar = PillNavigationBar(
      destinations: tabs,
      selectedIndex: selectedIndex,
      glass: glass,
      compact: compact,
      onSelected: onSelected,
      centre: centred ? add : null,
    );
    if (centred) {
      return SizedBox(
        height: PillNavigationBar.height,
        child: Align(alignment: Alignment.bottomCenter, child: bar),
      );
    }
    return SizedBox(
      height: PillNavigationBar.height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: bar),
          const SizedBox(width: 12),
          // Centred on the bar at either size.
          AnimatedPadding(
            duration: reduceMotion(context)
                ? Duration.zero
                : PillNavigationBar.resize,
            curve: Curves.easeOut,
            padding: EdgeInsets.only(
              bottom: compact
                  ? (PillNavigationBar.compactHeight -
                            MainAddButton.compactSize) /
                        2
                  : (PillNavigationBar.height - MainAddButton.size) / 2,
            ),
            child: add,
          ),
        ],
      ),
    );
  }
}

/// The Ledger top bar kept above a tab's list. Clear while the list is at
/// its top; once it scrolls, solid over a hairline.
class PinnedTopBar extends StatelessWidget {
  const PinnedTopBar({required this.scrolled, required this.child, super.key});

  final bool scrolled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final background = Theme.of(context).scaffoldBackgroundColor;
    final border = PesaColors.of(context).border;
    return AnimatedContainer(
      duration: reduceMotion(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: background,
        border: Border(
          bottom: BorderSide(
            color: scrolled ? border : border.withValues(alpha: 0),
          ),
        ),
      ),
      child: child,
    );
  }
}

/// Fades a tab's content out as it reaches the tab bar, rather than cutting
/// it off at the bar's top edge. It takes no taps.
class TabBarFade extends StatelessWidget {
  const TabBarFade({this.extra = 0, super.key});

  static const height = 24.0;

  /// More height under the fade, where content passes under the bar.
  final double extra;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        // Ledger: no fade; the pill carries its own surface, and the app
        // uses no gradients.
        child: SizedBox(height: height + extra),
      ),
    );
  }
}

/// One tab in [PillNavigationBar].
class PillDestination {
  const PillDestination({
    required this.id,
    required this.branch,
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  /// The semantics identifier UI flows tap, such as `nav-home`.
  final String id;

  /// The branch the tab opens.
  final ShellBranch branch;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// The floating pill from the design: icons over labels, the current tab in
/// the text colour and bold, with no indicator behind it. A
/// [selectedIndex] of -1 shows no tab as current.
class PillNavigationBar extends StatelessWidget {
  const PillNavigationBar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    this.glass = false,
    this.compact = false,
    this.centre,
    super.key,
  });

  static const height = 68.0;

  /// The room [centre] takes at the bar's middle: the round add button and
  /// a little space each side of it.
  static const centreWidth = MainAddButton.size + 8;

  /// Icons only, while a tab's list scrolls on.
  static const compactHeight = 48.0;

  /// How long the bar takes to go small or back.
  static const resize = Duration(milliseconds: 220);

  /// Icons without labels, [compactHeight] high, as a list scrolls on;
  /// the labels stay in what screen readers hear.
  final bool compact;

  /// The space iOS leaves each side of and under its tab bar.
  static const iPhoneInset = 21.0;

  /// On Android: the space under the bar.
  static const androidInset = 20.0;

  /// Translucent and blurred, with the content showing faintly through
  /// it: on iPhone, like iOS's own tab bar, and with the Glass look.
  final bool glass;

  final List<PillDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// Shown at the bar's exact middle, [centreWidth] wide, between the first
  /// half of [destinations] and the rest, each half's tabs sharing its side
  /// evenly: Personal's add button, between Activity and Plan.
  final Widget? centre;

  /// How many tabs sit left of [centre].
  int get _before => destinations.length ~/ 2;

  /// Each tab's width in a bar [width] wide.
  List<double> tabWidths(double width) {
    final count = destinations.length;
    if (centre == null) return List.filled(count, width / count);
    final side = math.max(0.0, width - centreWidth) / 2;
    return [
      for (var i = 0; i < count; i++)
        i < _before ? side / _before : side / (count - _before),
    ];
  }

  /// The text size for every tab's label: the phone's, or smaller when a
  /// label, in bold as when chosen, would not fit its tab's [widths] at it.
  /// Never smaller than the usual size if that fits.
  TextScaler labelScaler(BuildContext context, List<double> widths) {
    final style = _PillItem.labelStyle(context, selected: true);
    // The share of its room the tightest label would take at [scaler].
    double fill(TextScaler scaler) {
      var fill = 0.0;
      for (final (i, d) in destinations.indexed) {
        final painter = TextPainter(
          text: TextSpan(text: d.label, style: style),
          textDirection: Directionality.of(context),
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final room = widths[i] - 2 * _PillItem.labelPadding;
        fill = math.max(fill, room <= 0 ? 0 : painter.width / room);
        painter.dispose();
      }
      return fill;
    }

    final base = MediaQuery.textScalerOf(context);
    final size = style.fontSize ?? 11;
    var scaler = base;
    // Width is not quite in proportion to size (letter spacing does not
    // grow), so narrow it down in a few steps.
    for (var i = 0; i < 4; i++) {
      final f = fill(scaler);
      if (f <= 1 || f == 0) return scaler;
      scaler = TextScaler.linear(scaler.scale(size) / size / f * 0.99);
    }
    return scaler;
  }

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    const shape = StadiumBorder();

    final bar = AnimatedContainer(
      duration: reduceMotion(context) ? Duration.zero : resize,
      curve: Curves.easeOut,
      height: compact ? compactHeight : height,
      decoration: ShapeDecoration(
        color: glass
            ? colors.floating.withValues(alpha: 0.72)
            : colors.floating,
        shape: shape,
        shadows: colors.floatingShadow,
      ),
      // The outline drawn over the tabs rather than taking room from them,
      // so the add button fits the small bar's full height.
      foregroundDecoration: ShapeDecoration(
        shape: StadiumBorder(side: BorderSide(color: colors.border)),
      ),
      child: Material(
        type: MaterialType.transparency,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        // Every label at one size: the phone's text size, or, when the
        // longest name would not fit its tab at that size, the size at
        // which it does, so no label ends in "..." and none looks smaller
        // than the others.
        child: LayoutBuilder(
          builder: (context, constraints) {
            Widget item(int index) => Expanded(
              child: _PillItem(
                destination: destinations[index],
                selected: index == selectedIndex,
                compact: compact,
                position: '${index + 1} of ${destinations.length}',
                onTap: () => onSelected(index),
              ),
            );
            final count = destinations.length;
            final centre = this.centre;
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: labelScaler(
                  context,
                  tabWidths(constraints.maxWidth),
                ),
              ),
              child: centre == null
                  ? Row(children: [for (var i = 0; i < count; i++) item(i)])
                  : Row(
                      children: [
                        // Two equal sides, so [centre] is at the middle.
                        Expanded(
                          child: Row(
                            children: [
                              for (var i = 0; i < _before; i++) item(i),
                            ],
                          ),
                        ),
                        SizedBox(
                          width: centreWidth,
                          // Back to the phone's text size: the button's
                          // tooltip is not a tab label.
                          child: MediaQuery(
                            data: MediaQuery.of(context),
                            child: Center(child: centre),
                          ),
                        ),
                        Expanded(
                          child: Row(
                            children: [
                              for (var i = _before; i < count; i++) item(i),
                            ],
                          ),
                        ),
                      ],
                    ),
            );
          },
        ),
      ),
    );
    if (!glass) return bar;
    return ClipPath(
      clipper: const ShapeBorderClipper(shape: StadiumBorder()),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: bar,
      ),
    );
  }
}

class _PillItem extends StatelessWidget {
  const _PillItem({
    required this.destination,
    required this.selected,
    required this.position,
    required this.onTap,
    this.compact = false,
  });

  final PillDestination destination;
  final bool selected;
  final bool compact;
  final String position;
  final VoidCallback onTap;

  /// Space each side of a label, clear of the bar's rounded ends.
  static const labelPadding = 5.0;

  static TextStyle labelStyle(BuildContext context, {required bool selected}) {
    final color = selected
        ? PesaColors.of(context).link
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Theme.of(context).textTheme.labelSmall!.copyWith(
      color: color,
      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = selected
        ? PesaColors.of(context).link
        : scheme.onSurfaceVariant;

    return Semantics(
      identifier: destination.id,
      container: true,
      button: true,
      selected: selected,
      label: '${destination.label}, tab $position',
      // The InkWell's tap is hidden with its semantics; give it back so a
      // screen reader can open the tab.
      onTap: onTap,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              selected ? destination.selectedIcon : destination.icon,
              size: 24,
              color: color,
            ),
            // The label folds away while the bar is small.
            ClipRect(
              child: AnimatedAlign(
                duration: reduceMotion(context)
                    ? Duration.zero
                    : PillNavigationBar.resize,
                curve: Curves.easeOut,
                alignment: Alignment.topCenter,
                heightFactor: compact ? 0 : 1,
                child: AnimatedOpacity(
                  duration: reduceMotion(context)
                      ? Duration.zero
                      : PillNavigationBar.resize,
                  opacity: compact ? 0 : 1,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      _PillItem.labelPadding,
                      3,
                      _PillItem.labelPadding,
                      0,
                    ),
                    child: Text(
                      destination.label,
                      maxLines: 1,
                      softWrap: false,
                      style: labelStyle(context, selected: selected),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
