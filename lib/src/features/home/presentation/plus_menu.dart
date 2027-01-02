import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/enums.dart';
import '../../../domain/goals/savings_goal.dart';
import '../../../domain/spaces/space.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/accessibility.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../theme/pesa_colors.dart';
import '../../activity/presentation/add_transaction_sheet.dart';
import '../../balances/presentation/add_account_sheet.dart';
import '../../consulting/presentation/client_picker.dart';
import '../../consulting/presentation/clients_list_screen.dart';
import '../../consulting/presentation/time_entry_sheet.dart';
import '../../consulting/presentation/vendors_screen.dart';
import '../../debts/presentation/debt_sheet.dart';
import '../../goals/application/goals_overview_provider.dart';
import '../../goals/presentation/goal_add_sheet.dart';
import '../../goals/presentation/goal_sheet.dart';
import '../../lending/presentation/loan_sheet.dart';
import '../../plan/application/plan_providers.dart';
import '../../plan/presentation/plan_item_sheet.dart';
import '../../sales/presentation/records_sheets.dart';
import '../../stock/presentation/item_sheet.dart';
import '../../subscriptions/presentation/subscriptions_screen.dart';

/// The tab a Plus menu opens on, by its branch's name (`home`, `plan` …).
typedef PlusTab = String;

/// One thing the Plus menu can start.
class PlusAction {
  const PlusAction(this.id, this.label, this.icon, this.run, {this.subtitle});

  final String id;
  final String label;
  final IconData icon;
  final String? subtitle;

  /// Opens the action's own sheet or screen.
  final Future<void> Function(BuildContext context) run;
}

/// What a space can start from Plus: three or four actions first for each
/// tab, then every action in groups under More.
class PlusMenuSpec {
  PlusMenuSpec({
    required List<PlusAction> actions,
    required this._primary,
    required this._fallback,
    required this._groups,
  }) : actions = {for (final a in actions) a.id: a};

  final Map<String, PlusAction> actions;
  final Map<PlusTab, List<String>> _primary;
  final List<String> _fallback;
  final List<(String, List<String>)> _groups;

  /// The first actions on [tab]: only those this build can do.
  List<PlusAction> primaryOn(PlusTab tab) => [
    for (final id in _primary[tab] ?? _fallback) ?actions[id],
  ];

  /// More, as named groups of the actions this build can do; a group with
  /// none is left out.
  List<(String, List<PlusAction>)> get groups => [
    for (final (name, ids) in _groups)
      if ([for (final id in ids) ?actions[id]] case final list
          when list.isNotEmpty)
        (name, list),
  ];
}

CalendarDate _today(BuildContext context) => CalendarDate.local(
  ProviderScope.containerOf(context, listen: false).read(clockProvider)(),
);

YearMonth _planMonth(BuildContext context) =>
    ProviderScope.containerOf(context, listen: false).read(planMonthProvider);

/// Adds to the only goal, or to one picked from several; with none yet,
/// starts the first.
Future<void> _addToGoal(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final goals = (await container.read(goalsOverviewProvider.future)).goals;
  if (!context.mounted) return;
  if (goals.isEmpty) return showGoalSheet(context, today: _today(context));
  if (goals.length == 1) return showGoalAddSheet(context, goals.single);
  final goal = await showAppSheet<SavingsGoal>(
    context: context,
    builder: (context) => SheetBody(
      title: 'Add to goal',
      children: [
        for (final g in goals)
          ListTile(
            key: Key('plus-goal-${g.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text(g.name),
            onTap: () => Navigator.pop(context, g),
          ),
      ],
    ),
  );
  if (goal == null || !context.mounted) return;
  await showGoalAddSheet(context, goal);
}

/// The Plus menu of a space: [services] for a business that sells its
/// time, [canImport] where statements can be read, [paste] where messages
/// are pasted in (iPhone).
PlusMenuSpec plusMenuFor(
  SpaceKind kind, {
  bool services = false,
  bool canImport = true,
  bool paste = false,
}) {
  PlusAction? import(String id) => canImport
      ? PlusAction(
          id,
          'Import statement',
          Icons.upload_file_outlined,
          (c) => c.push<void>(AppRoutes.importStatement),
        )
      : null;
  const txn = PlusAction(
    'txn',
    'Add a transaction',
    Icons.add_circle_outline,
    showAddTransactionSheet,
  );
  const payYourself = PlusAction(
    'payYourself',
    'Pay yourself',
    Icons.person_outline,
    showPayYourselfSheet,
  );
  const putMoneyIn = PlusAction(
    'putMoneyIn',
    'Put money in',
    Icons.login,
    showPutMoneyInSheet,
  );

  if (kind == SpaceKind.business && services) {
    return PlusMenuSpec(
      actions: [
        PlusAction(
          'log',
          'Log time',
          Icons.schedule_outlined,
          (c) => showTimeEntrySheet(c, day: _today(c)),
        ),
        // Payments are recorded against an invoice, in Invoices.
        PlusAction(
          'pay',
          'Record payment',
          Icons.payments_outlined,
          (c) async => c.go(AppRoutes.money),
        ),
        PlusAction(
          'invoice',
          'Create invoice',
          Icons.request_quote_outlined,
          (c) => c.push<void>(AppRoutes.consultingNewInvoice),
        ),
        const PlusAction(
          'client',
          'Create client',
          Icons.person_add_alt,
          showClientForm,
        ),
        PlusAction(
          'engagement',
          'Create engagement',
          Icons.handshake_outlined,
          (c) async {
            final client = await pickConsultingClient(c, 'Engagement');
            if (client != null && c.mounted) {
              await c.push<void>(AppRoutes.consultingNewEngagement(client.id));
            }
          },
        ),
        PlusAction(
          'expense',
          'Record business expense',
          Icons.receipt_outlined,
          (c) => c.push<void>(AppRoutes.consultingExpenses),
        ),
        PlusAction('milestone', 'Add milestone', Icons.flag_outlined, (
          c,
        ) async {
          final client = await pickConsultingClient(c, 'Milestone');
          if (client != null && c.mounted) {
            await c.push<void>(AppRoutes.contract(client.name));
          }
        }),
        const PlusAction(
          'vendor',
          'Create vendor',
          Icons.storefront_outlined,
          showVendorForm,
        ),
        txn,
        payYourself,
        putMoneyIn,
        ?import('import'),
      ],
      primary: {
        'home': ['log', 'pay', 'invoice'],
        'people': ['client', 'engagement', 'pay'],
        'stock': ['log', 'milestone', 'engagement'],
        'money': ['invoice', 'pay', 'log'],
        'insights': ['expense', 'vendor', 'import'],
      },
      fallback: ['log', 'pay', 'invoice'],
      groups: [
        (
          'Money',
          ['pay', 'invoice', 'expense', 'txn', 'payYourself', 'putMoneyIn'],
        ),
        ('Work', ['log', 'engagement', 'milestone']),
        ('Contacts', ['client', 'vendor']),
        ('Records', ['import']),
      ],
    );
  }

  if (kind == SpaceKind.business) {
    return PlusMenuSpec(
      actions: [
        PlusAction(
          'sell',
          'Sell',
          Icons.point_of_sale_outlined,
          (c) => c.push<void>(AppRoutes.sell),
        ),
        const PlusAction(
          'bought',
          'Record purchase',
          Icons.inventory_2_outlined,
          showBoughtSheet,
        ),
        const PlusAction(
          'gotPaid',
          'Record payment received',
          Icons.south_west,
          showGotPaidSheet,
        ),
        const PlusAction(
          'paid',
          'Record supplier payment',
          Icons.north_east,
          showPaidSheet,
        ),
        const PlusAction(
          'item',
          'Add item',
          Icons.sell_outlined,
          showItemSheet,
        ),
        PlusAction(
          'count',
          'Count stock',
          Icons.checklist,
          (c) => c.push<void>(AppRoutes.countStock),
        ),
        PlusAction(
          'close',
          'Close day',
          Icons.lock_outline,
          (c) => c.push<void>(AppRoutes.closeDay),
        ),
        txn,
        payYourself,
        putMoneyIn,
        ?import('import'),
      ],
      primary: {
        'home': ['sell', 'bought', 'gotPaid', 'close'],
        'money': ['gotPaid', 'paid', 'bought'],
        'people': ['gotPaid', 'paid', 'sell'],
        'stock': ['item', 'count', 'bought'],
        'insights': ['sell', 'bought'],
      },
      fallback: ['sell', 'bought', 'gotPaid'],
      groups: [
        ('Money', ['sell', 'bought', 'gotPaid', 'paid', 'txn']),
        ('Stock', ['item', 'count']),
        ('Owner', ['payYourself', 'putMoneyIn']),
        ('Records', ['close', 'import']),
      ],
    );
  }

  return PlusMenuSpec(
    actions: [
      const PlusAction(
        'expense',
        'Record money out',
        Icons.north_east,
        showAddTransactionSheet,
      ),
      PlusAction(
        'income',
        'Record money in',
        Icons.south_west,
        (c) =>
            showAddTransactionSheet(c, direction: TransactionDirection.inflow),
      ),
      PlusAction(
        'budget',
        'Create budget',
        Icons.calendar_month_outlined,
        (c) => showPlanItemSheet(
          c,
          month: _planMonth(c),
          draft: const PlanItemDraft(purpose: PlanItemPurpose.budget),
        ),
      ),
      PlusAction(
        'item',
        'Add budget item',
        Icons.list_alt,
        (c) => showPlanItemSheet(
          c,
          month: _planMonth(c),
          draft: const PlanItemDraft(oneOff: true),
        ),
      ),
      PlusAction(
        'bill',
        'Add bill',
        Icons.repeat,
        (c) => showPlanItemSheet(
          c,
          month: _planMonth(c),
          draft: const PlanItemDraft(purpose: PlanItemPurpose.bill),
        ),
        subtitle: 'Rent, fees, chama',
      ),
      const PlusAction(
        'subscription',
        'Add subscription',
        Icons.autorenew,
        showSubscriptionSheet,
      ),
      PlusAction(
        'goal',
        'Create goal',
        Icons.flag_outlined,
        (c) => showGoalSheet(c, today: _today(c)),
      ),
      const PlusAction(
        'addToGoal',
        'Add to goal',
        Icons.savings_outlined,
        _addToGoal,
      ),
      const PlusAction(
        'account',
        'Add account',
        Icons.account_balance_outlined,
        showAddAccountSheet,
      ),
      PlusAction(
        'debt',
        'Add debt',
        Icons.account_balance_wallet_outlined,
        (c) => showDebtSheet(c, today: _today(c)),
      ),
      PlusAction(
        'lent',
        'Record loan given',
        Icons.people_outline,
        (c) => showLoanSheet(c, today: _today(c)),
      ),
      ?import('import'),
      if (paste)
        PlusAction(
          'paste',
          'Paste messages',
          Icons.content_paste,
          (c) => c.push<void>(AppRoutes.pasteMessages),
        ),
    ],
    primary: {
      'home': ['expense', 'income', 'budget'],
      'activity': ['expense', 'income', 'import'],
      'plan': ['budget', 'item', 'bill'],
      'goals': ['goal', 'addToGoal', 'debt'],
      'insights': ['expense', 'import'],
    },
    fallback: ['expense', 'income', 'budget'],
    groups: [
      ('Money', ['expense', 'income']),
      (
        'Planning',
        ['budget', 'item', 'bill', 'subscription', 'goal', 'addToGoal'],
      ),
      ('Accounts', ['account', 'debt', 'lent']),
      ('Records', ['import', 'paste']),
    ],
  );
}

/// Opens [spec]'s menu for [tab], titled [title], over the screen and
/// rising from the Plus at [from]; then runs the action picked.
Future<void> showPlusMenu(
  BuildContext context, {
  required PlusMenuSpec spec,
  required PlusTab tab,
  required String title,
  required Rect from,
}) async {
  final picked = await Navigator.of(context).push<PlusAction>(
    _PlusMenuRoute(
      spec: spec,
      tab: tab,
      title: title,
      from: from,
      still: reduceMotion(context),
    ),
  );
  if (picked == null || !context.mounted) return;
  unawaited(HapticFeedback.lightImpact());
  await picked.run(context);
}

class _PlusMenuRoute extends PopupRoute<PlusAction> {
  _PlusMenuRoute({
    required this.spec,
    required this.tab,
    required this.title,
    required this.from,
    required this.still,
  });

  final PlusMenuSpec spec;
  final PlusTab tab;
  final String title;
  final Rect from;
  final bool still;

  @override
  Color? get barrierColor => const Color(0x5C000000);

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Close';

  @override
  Duration get transitionDuration =>
      still ? Duration.zero : const Duration(milliseconds: 260);

  @override
  Duration get reverseTransitionDuration =>
      still ? Duration.zero : const Duration(milliseconds: 180);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final size = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    final iPhone = Theme.of(context).platform == TargetPlatform.iOS;
    final bottom = size.height - from.top + 12;
    final curve = CurvedAnimation(
      parent: animation,
      curve: const Cubic(0.2, 0.9, 0.2, 1),
      reverseCurve: Curves.easeIn,
    );
    return Stack(
      children: [
        PositionedDirectional(
          start: 12,
          end: 12,
          bottom: bottom,
          child: FadeTransition(
            opacity: curve,
            child: AnimatedBuilder(
              animation: curve,
              builder: (context, child) => Transform.translate(
                offset: Offset(0, 18 * (1 - curve.value)),
                child: Transform.scale(
                  scale: 0.96 + 0.04 * curve.value,
                  alignment: AlignmentDirectional.bottomEnd,
                  child: child,
                ),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(160, size.height - bottom - top - 16),
                ),
                child: _PlusPanel(
                  spec: spec,
                  tab: tab,
                  title: title,
                  radius: iPhone ? 22 : 28,
                ),
              ),
            ),
          ),
        ),
        // The Plus, turned to a close mark, where it was.
        Positioned.fromRect(
          rect: from,
          child: _CloseButton(turn: curve),
        ),
      ],
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.turn});

  final Animation<double> turn;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Close',
      excludeSemantics: true,
      child: Material(
        key: const Key('plus-close'),
        color: scheme.primary,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).pop(),
          child: Center(
            child: RotationTransition(
              turns: Tween<double>(begin: 0, end: 0.125).animate(turn),
              child: Icon(Icons.add, size: 28, color: scheme.onPrimary),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlusPanel extends StatefulWidget {
  const _PlusPanel({
    required this.spec,
    required this.tab,
    required this.title,
    required this.radius,
  });

  final PlusMenuSpec spec;
  final PlusTab tab;
  final String title;
  final double radius;

  @override
  State<_PlusPanel> createState() => _PlusPanelState();
}

class _PlusPanelState extends State<_PlusPanel> {
  String? _open;

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final primary = widget.spec.primaryOn(widget.tab);
    final hair = Divider(
      height: 1,
      thickness: 1,
      indent: 64,
      color: colors.border,
    );
    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: 'Add or record · ${widget.title}',
      child: Material(
        key: const Key('plus-menu'),
        color: colors.floating,
        elevation: colors.floatingElevation,
        shadowColor: colors.shadow,
        borderRadius: BorderRadius.circular(widget.radius),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Caption(widget.title, top: 14),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: 4, bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, a) in primary.indexed) ...[
                      if (i > 0) hair,
                      _ActionRow(action: a),
                    ],
                    const _Caption('More', top: 16),
                    for (final (name, actions) in widget.spec.groups)
                      _Group(
                        name: name,
                        actions: actions,
                        open: _open == name,
                        onTap: () =>
                            setState(() => _open = _open == name ? null : name),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text, {required this.top});

  final String text;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.fromSTEB(16, top, 16, 4),
    child: Semantics(
      header: true,
      child: Text(
        text.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall!.copyWith(
          color: PesaColors.of(context).textMuted,
          letterSpacing: 0.8,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({required this.action, this.small = false});

  final PlusAction action;

  /// A row inside an open group: smaller, its icon without a disc.
  final bool small;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final subtitle = small ? null : action.subtitle;
    return InkWell(
      key: Key('plus-${small ? 'more-' : ''}${action.id}'),
      onTap: () => Navigator.of(context).pop(action),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: small ? 48 : 56),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(small ? 24 : 16, 6, 16, 6),
          child: Row(
            children: [
              if (small)
                SizedBox(
                  width: 30,
                  child: Icon(
                    action.icon,
                    size: 18,
                    color: theme.colorScheme.onSurface,
                  ),
                )
              else
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    action.icon,
                    size: 19,
                    color: theme.colorScheme.primary,
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      action.label,
                      style: theme.textTheme.bodyLarge!.copyWith(
                        fontWeight: small ? FontWeight.w500 : null,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall!.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({
    required this.name,
    required this.actions,
    required this.open,
    required this.onTap,
  });

  final String name;
  final List<PlusAction> actions;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final still = reduceMotion(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            key: Key('plus-group-$name'),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 50),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: theme.textTheme.bodyLarge!.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (!open)
                            Text(
                              actions.map((a) => a.label).join(' · '),
                              style: theme.textTheme.bodySmall!.copyWith(
                                color: colors.textMuted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    ExcludeSemantics(
                      child: AnimatedRotation(
                        turns: open ? 0.5 : 0,
                        duration: still
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        child: Icon(
                          Icons.expand_more,
                          size: 20,
                          color: colors.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: still ? Duration.zero : const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: open
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final a in actions) _ActionRow(action: a, small: true),
                  ],
                )
              : const SizedBox(width: double.infinity),
        ),
        Divider(
          height: 1,
          thickness: 1,
          indent: 16,
          endIndent: 16,
          color: colors.border,
        ),
      ],
    );
  }
}
