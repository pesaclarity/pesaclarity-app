import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../domain/budget/budget_alerts.dart';
import '../../../domain/categories/default_categories.dart';
import '../../../domain/plan/month_plan.dart';
import '../../../domain/plan/plan_groups.dart';
import '../../../domain/reminders/reminder_settings.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/semantic_ids.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/beside_or_under.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/hero_figure_card.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/brand_tokens.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../debts/presentation/debts_screen.dart' show monthLabel;
import '../../debts/presentation/leftover_repayment_cards.dart';
import '../../income/application/income_providers.dart'
    show untilNextMoneyProvider;
import '../../reminders/application/reminders_controller.dart';
import '../application/budget_alert_providers.dart';
import '../application/plan_providers.dart';
import 'bills_calendar_view.dart';
import 'budget_alert_cards.dart';
import 'mark_paid_sheet.dart';
import 'payday_banner.dart';
import 'plan_item_sheet.dart';

/// Plan tab: what's coming, and is it covered?
class PlanScreen extends ConsumerStatefulWidget {
  const PlanScreen({super.key});

  @override
  ConsumerState<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends ConsumerState<PlanScreen> {
  bool _pendingOnly = false;

  /// The bills heading, for Home's "Coming up" to scroll to.
  final _billsKey = GlobalKey();
  int _focusHandled = 0;

  @override
  Widget build(BuildContext context) {
    final focus = ref.watch(billsFocusProvider);
    if (focus != _focusHandled) {
      _focusHandled = focus;
      // Twice: once the bills are built, then once the calendar has loaded.
      for (final delay in const [Duration.zero, Duration(milliseconds: 300)]) {
        Future<void>.delayed(delay, () {
          final target = _billsKey.currentContext;
          if (target != null && target.mounted) {
            Scrollable.ensureVisible(target, alignment: 0.05);
          }
        });
      }
    }
    final month = ref.watch(planMonthProvider);
    final current = ref.watch(currentMonthProvider);
    final view = ref.watch(planViewProvider(month));
    final categories = ref.watch(planCategoriesProvider).value ?? const [];
    final names = {for (final c in categories) c.id: c.name};

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            Layout.gutter,
            16,
            Layout.gutter,
            Layout.tabEnd(context),
          ),
          children: [
            _Header(month),
            if (month == current) ...[
              const _MyPlanEntry(),
              const PaydayBanner(),
            ],
            ...switch (view) {
              AsyncData(:final value) => _body(context, value, names),
              AsyncError() => [
                ErrorView(
                  'Your plan could not load.',
                  onRetry: () {
                    if (ref.read(monthCloseProvider).hasError) {
                      ref.invalidate(monthCloseProvider);
                    }
                    if (ref.read(carriedArrearsProvider).hasError) {
                      ref.invalidate(carriedArrearsProvider);
                    }
                    refreshPlan(ref);
                  },
                ),
              ],
              _ => [const LoadingView(inList: true)],
            },
          ],
        ),
      ),
    );
  }

  List<Widget> _body(
    BuildContext context,
    PlanView view,
    Map<int, String> names,
  ) {
    final theme = Theme.of(context);
    final rows = [
      for (final row in view.categoryRows)
        if (!_pendingOnly || row.status != PlanStatus.done) row,
    ];

    final overCount = view.categoryRows
        .where((r) => r.status == PlanStatus.over)
        .length;
    return [
      if (!view.isClosed) const LeftoverRepaymentCards(),
      // Ledger: what is left, large, with one bar part a budget.
      _LeftHero(
        view,
        current: view.plan.month == ref.watch(currentMonthProvider),
      ),
      SectionTitle(
        'Budgets',
        action: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (overCount > 0)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: Text(
                  '$overCount over',
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: PesaColors.of(context).textMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            TextButton(
              onPressed: () => setState(() => _pendingOnly = !_pendingOnly),
              style: TextButton.styleFrom(
                foregroundColor: PesaColors.of(context).link,
              ),
              child: Text(_pendingOnly ? 'Show all' : 'Pending only'),
            ),
          ],
        ),
      ),
      _CategoryList(
        rows: rows,
        names: names,
        alerts:
            view.isClosed || view.plan.month != ref.watch(currentMonthProvider)
            ? null
            : ref.watch(remindersControllerProvider).value,
        plan: view.plan,
        emptyText: view.categoryRows.isEmpty
            ? 'Add rent, salary and other bills below to see how each '
                  'category is doing.'
            : 'Every category is done.',
      ),
      const SectionTitle('Income and plan'),
      _IncomeCard(view),
      const SizedBox(height: Layout.cardGap),
      _SurplusCard(view),
      if (view.isClosed) ...[
        const SizedBox(height: 24),
        Text(
          'This month is closed. Its figures were frozen at month end, and '
          'unpaid bills moved to the next month as arrears.',
          style: theme.textTheme.bodySmall,
        ),
      ] else
        _LinesSection(key: _billsKey, view: view, names: names),
    ];
  }
}

/// The way into My plan: one line, with how long the money lasts and the
/// daily amount once the plan is known.
class _MyPlanEntry extends ConsumerWidget {
  const _MyPlanEntry();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final plan = ref.watch(untilNextMoneyProvider).value;
    final unit = Money.major(1).minorUnits;
    final summary = plan == null
        ? ''
        : 'Lasts to ${dayLabel(plan.lastDay)} · '
              '${shownMoney(context, (plan.dailyMinor + unit ~/ 2) ~/ unit * unit)}/day';
    return Padding(
      padding: const EdgeInsets.only(bottom: Layout.cardGap),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('plan-my-plan'),
          onTap: () => context.go(AppRoutes.myPlan),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: Layout.minTouch),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                start: Layout.cardPadding,
                end: 8,
                top: 12,
                bottom: 12,
              ),
              child: Row(
                children: [
                  Text('My plan', style: theme.textTheme.bodyLarge),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      summary,
                      key: const Key('plan-my-plan-summary'),
                      textAlign: TextAlign.end,
                      // Wraps at large text rather than cut the amount.
                      style: theme.textTheme.bodyMedium!.copyWith(
                        color: PesaColors.of(context).textMuted,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    color: PesaColors.of(context).textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header(this.month);

  final YearMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(planMonthProvider.notifier);
    return TabHeader(
      'Plan',
      semanticsId: SemanticIds.titlePlan,
      actions: [
        IconButton(
          tooltip: 'Previous month',
          icon: const Icon(Icons.chevron_left),
          onPressed: () => notifier.show(month.previous),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            monthLabel(month),
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        IconButton(
          tooltip: 'Next month',
          icon: const Icon(Icons.chevron_right),
          onPressed: () => notifier.show(month.next),
        ),
        const AmountsEye(),
      ],
    );
  }
}

String _amount(BuildContext context, int minor) =>
    shownMoney(context, minor, withCurrency: false);

/// Plan's lead figure (Ledger): what is left of the month's budgets, the
/// spent and the budgeted under it, and a bar with one part a budget, each
/// filled by its spent share.
class _LeftHero extends StatelessWidget {
  const _LeftHero(this.view, {required this.current});

  final PlanView view;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final plan = view.plan;
    // Budgets are the rows of money going out; income is not a budget.
    final rows = [
      for (final r in view.categoryRows)
        if (r.plannedMinor > 0 &&
            !plan.incomeLines.any((l) => l.categoryId == r.categoryId))
          r,
    ];
    final budgeted = rows.fold<int>(0, (s, r) => s + r.plannedMinor);
    final spent = rows.fold<int>(0, (s, r) => s + r.actualMinor);
    final left = budgeted - spent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroFigureCard(
          key: const Key('plan-left'),
          label: current
              ? 'Left this month'
              : 'Left in ${monthLabel(view.plan.month)}',
          figure: 'KES ${wholeAmount(left)}',
          caption:
              '${_amount(context, spent)} spent of '
              '${_amount(context, budgeted)} budgeted',
          showEye: false,
          belowZero: left < 0,
        ),
        if (rows.isNotEmpty) ...[
          const SizedBox(height: 6),
          ExcludeSemantics(
            child: SizedBox(
              height: 6,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, r) in rows.indexed) ...[
                    if (i > 0) const SizedBox(width: 3),
                    Expanded(
                      flex: math.max(1, r.plannedMinor ~/ 100),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(
                          value: (r.actualMinor / r.plannedMinor).clamp(
                            0.0,
                            1.0,
                          ),
                          minHeight: 6,
                          backgroundColor: colors.border,
                          // Only an overspent budget is coloured.
                          color: r.status == PlanStatus.over
                              ? theme.colorScheme.error
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// A card with [Layout.cardPadding] inside.
class _PaddedCard extends StatelessWidget {
  const _PaddedCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(Layout.cardPadding),
      child: child,
    ),
  );
}

/// Colours for the income bar, told apart by lightness as well as hue, so
/// neighbouring groups stay apart, with red-green colour blindness too (in
/// dark, Living is a cyan and School a blue). The legend names each one. Debt and Tax
/// reserve sit side by side, so Tax takes the amber beside Debt's red, as
/// the spending charts do.
Color planGroupColour(BuildContext context, PlanGroup group) {
  final colors = PesaColors.of(context);
  return switch (group) {
    PlanGroup.debt => colors.link,
    PlanGroup.tax => colors.warning,
    PlanGroup.living => colors.livingSeries,
    PlanGroup.school => colors.thirdSeries,
    PlanGroup.savings => colors.success,
  };
}

class _IncomeCard extends StatelessWidget {
  const _IncomeCard(this.view);

  final PlanView view;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final plan = view.plan;
    final expected = plan.expectedIncomeMinor;
    final planned = plan.plannedOutgoingMinor;
    final scale = expected > planned ? expected : planned;

    final String? note;
    if (expected == 0) {
      note = 'Add your salary or other income to compare.';
    } else {
      note = null;
    }

    return _PaddedCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${_amount(context, planned)} planned',
            style: AppTypography.headlineFigure(theme.colorScheme.onSurface),
          ),
          if (expected > 0) ...[
            const SizedBox(height: 4),
            Text.rich(
              TextSpan(
                text: 'of ${_amount(context, expected)} income · ',
                children: [
                  TextSpan(
                    text: planned > expected
                        ? '${_amount(context, planned - expected)} over'
                        : '${_amount(context, expected - planned)} free',
                    style: planned > expected
                        ? TextStyle(color: theme.colorScheme.error)
                        : null,
                  ),
                ],
              ),
              key: const Key('plan-income-subline'),
              style: theme.textTheme.bodyMedium!.copyWith(
                color: colors.textMuted,
              ),
            ),
          ],
          const SizedBox(height: 16),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(BrandTokens.pillRadius),
              child: SizedBox(
                height: 10,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final g in view.groups) ...[
                      Expanded(
                        flex: _flex(g.amountMinor, scale),
                        child: ColoredBox(
                          color: planGroupColour(context, g.group),
                        ),
                      ),
                      const SizedBox(width: 2),
                    ],
                    Expanded(
                      flex: scale == 0 ? 1 : _flex(scale - planned, scale),
                      child: ColoredBox(color: colors.border),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (view.groups.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 20,
              runSpacing: 8,
              children: [
                for (final g in view.groups)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: planGroupColour(context, g.group),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          '${g.group.label} ${_amount(context, g.amountMinor)}',
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
          if (note != null) ...[
            const SizedBox(height: 12),
            Text(note, style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }

  /// Flex out of 1,000, at least 1 so a small group still shows.
  static int _flex(int part, int whole) {
    if (whole <= 0 || part <= 0) return 0;
    final flex = part * 1000 ~/ whole;
    return flex < 1 ? 1 : flex;
  }
}

class _CategoryList extends StatelessWidget {
  const _CategoryList({
    required this.rows,
    required this.names,
    required this.emptyText,
    required this.plan,
    this.alerts,
  });

  final List<CategoryRow> rows;
  final Map<int, String> names;
  final String emptyText;
  final MonthPlan plan;

  /// Budget alert settings, this month only: its day-to-day categories
  /// open their own "Warn me at".
  final ReminderSettings? alerts;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return EmptyNote(emptyText);
    return Material(
      type: MaterialType.transparency,
      child: Column(
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1),
            _CategoryTile(
              row,
              _categoryName(row.categoryId, names),
              alerts: isBudgetCategory(plan, row.categoryId) ? alerts : null,
            ),
          ],
        ],
      ),
    );
  }
}

String _categoryName(int? id, Map<int, String> names) =>
    id == null ? uncategorisedName : names[id] ?? 'Removed category';

class _CategoryTile extends StatelessWidget {
  const _CategoryTile(this.row, this.name, {this.alerts});

  final CategoryRow row;
  final String name;

  /// Set when the row opens its budget alert sheet.
  final ReminderSettings? alerts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    // Only going over needs saying: the bar shows the rest.
    final over = row.status == PlanStatus.over;
    final colour = over ? theme.colorScheme.error : theme.colorScheme.onSurface;
    final progress = row.plannedMinor <= 0
        ? 1.0
        : (row.actualMinor / row.plannedMinor).clamp(0.0, 1.0);
    final settings = alerts;
    final id = row.categoryId;
    // A share of its own shows on the row; the share for all does not.
    final own = settings == null || id == null
        ? null
        : settings.budgetAlertCategoryPercents[id];
    final share = switch (own) {
      null => null,
      ReminderSettings.budgetAlertOff => 'alerts off',
      _ => 'warns at $own%',
    };

    // Ledger: the name, then spent of planned at the end, a thin bar in
    // green, or red once over, and how much over.
    final barColour = over ? theme.colorScheme.error : colors.successText;
    final tile = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BesideOrUnder(
            lead: Text(
              name,
              style: theme.textTheme.bodyLarge!.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            end: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: _amount(context, row.actualMinor),
                    style: AppTypography.amount(
                      size: 16,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  TextSpan(
                    text: ' of ${_amount(context, row.plannedMinor)}',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              color: barColour,
              backgroundColor: colors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          if (over || share != null) ...[
            const SizedBox(height: 6),
            Text(
              [
                if (over)
                  'Over by '
                      '${_amount(context, row.actualMinor - row.plannedMinor)}',
                ?share,
              ].join(' · '),
              style: theme.textTheme.bodySmall!.copyWith(
                color: over ? colour : colors.textMuted,
              ),
            ),
          ],
        ],
      ),
    );
    if (settings == null || id == null) return tile;
    return InkWell(
      key: Key('plan-category-$id'),
      onTap: () => showCategoryAlertSheet(
        context,
        categoryId: id,
        name: name,
        usedMinor: row.actualMinor,
        plannedMinor: row.plannedMinor,
      ),
      child: tile,
    );
  }
}

/// How the surplus is split, in words.
String surplusSplitLabel(int debtShareBasisPoints, {required bool hasDebt}) {
  if (!hasDebt) return 'All to savings';
  return switch (debtShareBasisPoints) {
    10000 => 'All to debt',
    7500 => 'Three quarters to debt, the rest to savings',
    5000 => 'Half to debt, half to savings',
    2500 => 'A quarter to debt, the rest to savings',
    0 => 'All to savings',
    _ => '${debtShareBasisPoints ~/ 100}% to debt, the rest to savings',
  };
}

class _SurplusCard extends ConsumerWidget {
  const _SurplusCard(this.view);

  final PlanView view;

  static const _shares = [10000, 7500, 5000, 2500, 0];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final surplus = view.surplus;
    final short = surplus.shortfallMinor > 0;
    final adjustable = !view.isClosed && view.hasDebt;
    final share = view.debtShareBasisPoints;
    final String? detail = short
        ? 'The plan is more than expected income'
        : adjustable
        ? null
        : surplusSplitLabel(share, hasDebt: view.hasDebt);

    return _PaddedCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const IconBadge(Icons.sync),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      short
                          ? 'Short by ${_amount(context, surplus.shortfallMinor)}'
                          : 'Surplus ${_amount(context, surplus.surplusMinor)}',
                      style: theme.textTheme.titleMedium,
                    ),
                    if (detail != null)
                      Text(
                        detail,
                        style: theme.textTheme.bodyMedium!.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (adjustable) ...[
            const SizedBox(height: 12),
            ChoiceMenu<int>(
              key: const Key('plan-surplus-split'),
              name: 'Split the surplus',
              expand: true,
              options: [
                for (final option in {..._shares, share})
                  (option, surplusSplitLabel(option, hasDebt: true)),
              ],
              value: share,
              onChanged: (chosen) => _split(ref, chosen),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _split(WidgetRef ref, int chosen) async {
    if (chosen == view.debtShareBasisPoints) return;
    await ref.read(planActionsProvider).setSurplusDebtShareBasisPoints(chosen);
    refreshPlan(ref);
  }
}

class _LinesSection extends ConsumerWidget {
  const _LinesSection({required this.view, required this.names, super.key});

  final PlanView view;
  final Map<int, String> names;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final shown = ref.watch(billsViewProvider);
    final month = view.plan.month;
    final lines = [...view.plan.lines]..sort(_byDue);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Bills, income and one-offs',
          action: AddButton(
            tooltip: 'Add to ${monthLabel(month)}',
            onPressed: () => showPlanItemSheet(context, month: month),
          ),
        ),
        AdaptiveSegmented<BillsView>(
          key: const Key('plan-bills-view'),
          name: 'Show bills as',
          segments: const [
            (BillsView.list, 'List'),
            (BillsView.calendar, 'Calendar'),
          ],
          segmentKey: (v) => Key('plan-bills-${v.name}'),
          selected: shown,
          onChanged: (v) => ref.read(billsViewProvider.notifier).show(v),
        ),
        const SizedBox(height: 12),
        if (shown == BillsView.calendar)
          BillsCalendarView(month: month)
        else if (lines.isEmpty)
          const EmptyNote(
            'Add what repeats, such as salary, rent and school fees, and '
            'one-offs for this month only.',
          )
        else
          Card(
            child: Column(
              children: [
                for (final (i, group) in _grouped(lines).indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  if (group.length == 1) ...[
                    ListTile(
                      title: Text(group.single.name),
                      subtitle: Text(_describe(group.single, names)),
                      trailing: Text(
                        _amount(context, group.single.amountMinor),
                        style: AppTypography.rowAmount(
                          theme.colorScheme.onSurface,
                        ),
                      ),
                      onTap: () => showPlanItemSheet(
                        context,
                        month: month,
                        line: group.single,
                      ),
                    ),
                    if (_markable(view, group.single))
                      _markedRow(view, group.single),
                  ] else
                    _BillWithParts(
                      parts: group,
                      describe: _describe(group.first, names),
                      amount: (minor) => _amount(context, minor),
                      onTap: () => showPlanItemSheet(
                        context,
                        month: month,
                        line: group.first,
                      ),
                    ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 8),
        const _SubscriptionsRow(),
      ],
    );
  }

  /// Whether [line] is a recurring bill that can be marked paid without a
  /// transaction (mockup 17): an outgoing one in an open month.
  static bool _markable(PlanView view, PlanLine line) =>
      !view.isClosed &&
      line.source == PlanLineSource.recurring &&
      line.sourceId != null &&
      line.dueDate != null &&
      !view.plan.isIncome(line);

  static Widget _markedRow(PlanView view, PlanLine line) {
    final payment = view.markedPaid
        .where(
          (p) =>
              p.recurringId == line.sourceId &&
              CalendarDate.local(p.dueOn) == line.dueDate,
        )
        .firstOrNull;
    final progress = [
      for (final c in view.review.categories)
        for (final l in c.lines)
          if (identical(l.line, line)) l,
    ].firstOrNull;
    return MarkedPaidRow(
      line: line,
      payment: payment,
      duplicateOf: payment == null ? null : view.possibleDuplicates[payment.id],
      isPaid: progress?.isPaid ?? false,
    );
  }

  /// [lines] with a bill's parts together, in the order they come.
  static List<List<PlanLine>> _grouped(List<PlanLine> lines) {
    final groups = <List<PlanLine>>[];
    for (final line in lines) {
      final last = groups.lastOrNull?.first;
      if (line.billName != null &&
          last != null &&
          last.billName != null &&
          last.sourceId == line.sourceId &&
          last.dueDate == line.dueDate) {
        groups.last.add(line);
      } else {
        groups.add([line]);
      }
    }
    return groups;
  }

  static int _byDue(PlanLine a, PlanLine b) {
    final aDue = a.dueDate;
    final bDue = b.dueDate;
    if (aDue != null && bDue != null) return aDue.compareTo(bDue);
    if (aDue != null) return -1;
    if (bDue != null) return 1;
    return a.name.compareTo(b.name);
  }

  static String _describe(PlanLine line, Map<int, String> names) {
    final category = _categoryName(line.categoryId, names);
    final what = switch (line.source) {
      PlanLineSource.recurring => 'Due ${dayLabel(line.dueDate!)}',
      PlanLineSource.oneOff => line.isMarkedPaid ? 'One-off, paid' : 'One-off',
      PlanLineSource.arrears =>
        line.isMarkedPaid ? 'Carried forward, paid' : 'Carried forward',
    };
    return '$what · $category';
  }
}

/// A bill with parts: "House · 2 parts", then each part on its own line,
/// "Water · about" for one that follows its last 3 months.
class _BillWithParts extends StatelessWidget {
  const _BillWithParts({
    required this.parts,
    required this.describe,
    required this.amount,
    required this.onTap,
  });

  final List<PlanLine> parts;
  final String describe;
  final String Function(int minor) amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium!.copyWith(
      color: PesaColors.of(context).textMuted,
    );
    final figure = AppTypography.rowAmount(theme.colorScheme.onSurface);
    final total = parts.fold(0, (s, p) => s + p.amountMinor);
    return InkWell(
      key: Key('plan-bill-parts-${parts.first.sourceId}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${parts.first.billName} · ${parts.length} parts',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(amount(total), style: figure),
              ],
            ),
            Text(describe.split(' · ').first, style: muted),
            const SizedBox(height: 6),
            for (final part in parts)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 12, top: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        part.isAbout ? '${part.name} · about' : part.name,
                        style: muted,
                      ),
                    ),
                    Text(amount(part.amountMinor), style: muted),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A day as Plan shows it, for example `5 Nov`.
String dayLabel(CalendarDate date) =>
    '${date.day} ${monthLabel(date.yearMonth).split(' ').first}';

/// Subscriptions, moved here from Settings (settings hierarchy §4): what
/// repeats sits with the plan. It reads nothing itself, so Plan stays as
/// quick as before.
class _SubscriptionsRow extends StatelessWidget {
  const _SubscriptionsRow();

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      key: const Key('plan-subscriptions'),
      leading: const RowIcon(Icons.autorenew_outlined),
      title: const Text('Subscriptions'),
      subtitle: const Text('What repeats, and what it costs'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push(AppRoutes.subscriptions),
    ),
  );
}
