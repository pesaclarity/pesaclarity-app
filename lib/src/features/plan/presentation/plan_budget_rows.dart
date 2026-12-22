import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/budget/budget_alerts.dart';
import '../../../domain/categories/default_categories.dart';
import '../../../domain/ledger/activity_feed.dart';
import '../../../domain/plan/month_plan.dart';
import '../../../domain/plan/plan_inputs.dart';
import '../../../domain/reminders/reminder_settings.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart' show monthName;
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/beside_or_under.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/plan_providers.dart';
import 'budget_alert_cards.dart';
import 'plan_history_sheet.dart';
import 'plan_item_sheet.dart';
import 'plan_move_sheet.dart';
import 'plan_part_sheet.dart';
import 'plan_screen.dart' show dayLabel;

/// Plan's budget rows (Ledger): each row is a category's spent of planned
/// with one short status, and opens in place to show why it is over, its
/// lines, where the money went and what can be done.

String _amount(BuildContext context, int minor) =>
    shownMoney(context, minor, withCurrency: false);

/// A category's name in Plan.
String planCategoryName(int? id, Map<int, String> names) =>
    id == null ? uncategorisedName : names[id] ?? 'Removed category';

/// Activity for [categoryId] in [month].
String _activityFor(int? categoryId, YearMonth month, {String? payee}) =>
    AppRoutes.activityWith(
      ActivityFilter(
        categoryId: categoryId,
        uncategorised: categoryId == null,
        // Exactly that payee's rows; a payment with no payee has no name
        // to filter by, so it opens the whole budget.
        payee: payee == unnamedPayee ? null : payee,
        from: month.firstDay,
        to: month.lastDay,
      ),
    );

/// The budget rows, one open at a time.
class PlanBudgetList extends StatefulWidget {
  const PlanBudgetList({
    required this.view,
    required this.rows,
    required this.names,
    required this.emptyText,
    this.alerts,
    super.key,
  });

  final PlanView view;
  final List<CategoryRow> rows;
  final Map<int, String> names;
  final String emptyText;

  /// Budget alert settings, this month only: its day-to-day categories
  /// offer their own "Warn me at".
  final ReminderSettings? alerts;

  @override
  State<PlanBudgetList> createState() => _PlanBudgetListState();
}

class _PlanBudgetListState extends State<PlanBudgetList> {
  /// The open row's category, with -1 for Uncategorised; null when none.
  int? _open;

  @override
  Widget build(BuildContext context) {
    if (widget.rows.isEmpty) return EmptyNote(widget.emptyText);
    final plan = widget.view.plan;
    return Material(
      type: MaterialType.transparency,
      child: Column(
        children: [
          for (final (i, row) in widget.rows.indexed) ...[
            if (i > 0) const Divider(height: 1),
            _BudgetRow(
              view: widget.view,
              row: row,
              name: planCategoryName(row.categoryId, widget.names),
              names: widget.names,
              alerts: isBudgetCategory(plan, row.categoryId)
                  ? widget.alerts
                  : null,
              open: _open == (row.categoryId ?? -1),
              onToggle: () => setState(() {
                final id = row.categoryId ?? -1;
                _open = _open == id ? null : id;
              }),
            ),
          ],
        ],
      ),
    );
  }
}

class _BudgetRow extends StatelessWidget {
  const _BudgetRow({
    required this.view,
    required this.row,
    required this.name,
    required this.names,
    required this.open,
    required this.onToggle,
    this.alerts,
  });

  final PlanView view;
  final CategoryRow row;
  final String name;
  final Map<int, String> names;
  final bool open;
  final VoidCallback onToggle;
  final ReminderSettings? alerts;

  /// What is still due in this category's bills, in an open month.
  int get _due {
    if (view.isClosed || !view.plan.isBillCategory(row.categoryId)) return 0;
    final progress = view.review.categories
        .where((c) => c.categoryId == row.categoryId)
        .firstOrNull;
    return progress?.lines.fold<int>(0, (s, l) => s + l.unpaidMinor) ?? 0;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final over = row.status == PlanStatus.over;
    final progress = row.plannedMinor <= 0
        ? 1.0
        : (row.actualMinor / row.plannedMinor).clamp(0.0, 1.0);
    final id = row.categoryId;
    // A share of its own shows on the row; the share for all does not.
    final own = alerts == null || id == null
        ? null
        : alerts!.budgetAlertCategoryPercents[id];
    final share = switch (own) {
      null => null,
      ReminderSettings.budgetAlertOff => 'alerts off',
      _ => 'warns at $own%',
    };
    final due = _due;
    final bill = view.plan.isBillCategory(id);
    // One short status: over, still due, or paid.
    final status = over
        ? 'Over by ${_amount(context, row.actualMinor - row.plannedMinor)}'
        : due > 0
        ? '${_amount(context, due)} still due'
        : bill && row.status == PlanStatus.done
        ? 'Paid'
        : null;
    final barColour = over ? theme.colorScheme.error : colors.successText;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: open,
          child: InkWell(
            key: Key('plan-category-${id ?? 'none'}'),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: BesideOrUnder(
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
                                    size: AppTypography.rowAmountSize,
                                    color: theme.colorScheme.onSurface,
                                  ),
                                ),
                                TextSpan(
                                  text:
                                      ' of ${_amount(context, row.plannedMinor)}',
                                  style: theme.textTheme.bodySmall!.copyWith(
                                    color: colors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      ExcludeSemantics(
                        child: AnimatedRotation(
                          turns: open ? 0.5 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: Icon(
                            Icons.expand_more,
                            size: 20,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    ],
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
                  if (status != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      status,
                      style: theme.textTheme.bodySmall!.copyWith(
                        color: over
                            ? theme.colorScheme.error
                            : colors.textMuted,
                        fontWeight: over ? FontWeight.w600 : null,
                      ),
                    ),
                  ],
                  if (share != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      share,
                      style: theme.textTheme.bodySmall!.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: open
              ? _BudgetBody(
                  view: view,
                  row: row,
                  name: name,
                  names: names,
                  alerts: alerts,
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// An open budget: why it is over, its lines, where the money went, and
/// what can be done.
class _BudgetBody extends ConsumerWidget {
  const _BudgetBody({
    required this.view,
    required this.row,
    required this.name,
    required this.names,
    this.alerts,
  });

  final PlanView view;
  final CategoryRow row;
  final String name;
  final Map<int, String> names;
  final ReminderSettings? alerts;

  /// Other day-to-day budgets with money left, the most first.
  List<MoveSource> get _sources => [
    for (final r in view.categoryRows)
      if (r.categoryId case final id?
          when id != row.categoryId &&
              isBudgetCategory(view.plan, id) &&
              r.plannedMinor > r.actualMinor)
        MoveSource(
          categoryId: id,
          name: planCategoryName(id, names),
          spareMinor: r.plannedMinor - r.actualMinor,
        ),
  ]..sort((a, b) => b.spareMinor.compareTo(a.spareMinor));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = view.plan.month;
    final id = row.categoryId;
    final payees = ref.watch(planPayeesProvider(month)).value;
    final top = payees?.now[id] ?? const <PayeeSpend>[];
    final over = row.status == PlanStatus.over;
    final lines =
        view.review.categories
            .where((c) => c.categoryId == id)
            .firstOrNull
            ?.lines ??
        const <LineProgress>[];
    // Money moves between day-to-day budgets in an open month.
    final canMove =
        !view.isClosed && id != null && isBudgetCategory(view.plan, id);
    final sources = canMove ? _sources : const <MoveSource>[];
    final overBy = row.actualMinor - row.plannedMinor;
    // Over: one tap covers it from the budget with the most left.
    final cover =
        over && sources.isNotEmpty && sources.first.spareMinor >= overBy
        ? sources.first
        : null;
    final leftOver = id != null && view.leftOver.contains(id);
    void adjust({int? totalMinor}) => showAdjustSheet(
      context,
      month: month,
      categoryId: id!,
      name: name,
      plannedMinor: row.plannedMinor,
      lines: [for (final l in lines) l.line],
      sources: sources,
      totalMinor: totalMinor,
      moveMinor: over ? overBy : null,
    );
    final moves = [
      for (final m in view.plan.moves)
        if (m.fromCategoryId == id || m.toCategoryId == id) m,
    ];
    // Parts split a top-level day-to-day budget by its subcategories.
    final all = ref.watch(planCategoryInfosProvider);
    final topLevel =
        id != null && all.any((c) => c.id == id && c.parentId == null);
    final parts = view.plan.partsOf(id);
    final canSplit = canMove && topLevel;
    final free = [
      for (final c in all)
        if (c.parentId == id &&
            !c.archived &&
            !parts.any((p) => p.categoryId == c.id))
          c,
    ];
    final split = parts.fold<int>(0, (s, p) => s + p.amountMinor);
    final unsplit = row.plannedMinor - split;
    // What was left last month, only shown: safe-to-spend stays the same.
    final rollsOver = view.plan.rollsOver(id);
    final carry = rollsOver
        ? ref.watch(planCarryProvider((month, id!))).value ?? 0
        : 0;

    return Padding(
      key: Key('plan-budget-body-${id ?? 'none'}'),
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (carry > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '+${_amount(context, carry)} from ${monthName(month.previous)}',
                key: Key('plan-carry-$id'),
                style: Theme.of(context).textTheme.bodySmall!
                    .copyWith(color: PesaColors.of(context).textMuted),
              ),
            ),
          if (over && top.isNotEmpty) ...[
            const _Cap('Why'),
            for (final p in top.take(2))
              _WhyLine(spend: p, before: payees!.beforeOf(id, p.name)),
          ],
          if (lines.isNotEmpty) ...[
            const _Cap('Lines'),
            for (final l in lines)
              _LineRow(
                progress: l,
                bill: view.plan.isBillCategory(id),
                onTap: view.isClosed
                    ? null
                    : () => showPlanItemSheet(
                        context,
                        month: month,
                        line: l.line,
                      ),
              ),
          ],
          if (parts.isNotEmpty) ...[
            const _Cap('Parts'),
            for (final p in parts)
              _PartRow(
                part: p,
                name: planCategoryName(p.categoryId, names),
                spentMinor: payees?.subcategories[p.categoryId] ?? 0,
                onTap: canSplit
                    ? () => showPartSheet(
                        context,
                        month: month,
                        budgetId: id,
                        free: free,
                        first: false,
                        part: p,
                        partName: planCategoryName(p.categoryId, names),
                      )
                    : null,
              ),
            if (unsplit != 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  unsplit > 0
                      ? '${_amount(context, unsplit)} not in a part'
                      : 'Parts are ${_amount(context, -unsplit)} over',
                  style: Theme.of(context).textTheme.bodySmall!.copyWith(
                    color: unsplit > 0
                        ? PesaColors.of(context).textMuted
                        : Theme.of(context).colorScheme.error,
                  ),
                ),
              ),
          ],
          if (top.isNotEmpty) ...[
            _Cap(
              'Where it went',
              action: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: PesaColors.of(context).link,
                ),
                onPressed: () => context.go(_activityFor(id, month)),
                child: Text('All ${top.fold<int>(0, (s, p) => s + p.count)}'),
              ),
            ),
            for (final p in top.take(3))
              _PayeeRow(
                spend: p,
                onTap: () => context.go(_activityFor(id, month, payee: p.name)),
              ),
          ] else if (payees != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Nothing spent yet',
                style: Theme.of(context).textTheme.bodySmall!
                    .copyWith(color: PesaColors.of(context).textMuted),
              ),
            ),
          if (moves.isNotEmpty) ...[
            const _Cap('Moved'),
            for (final m in moves)
              _MoveRow(
                move: m,
                into: m.toCategoryId == id,
                other: planCategoryName(
                  m.toCategoryId == id ? m.fromCategoryId : m.toCategoryId,
                  names,
                ),
                canUndo: !view.isClosed,
              ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (cover != null && !leftOver)
                LedgerChip(
                  key: Key('plan-cover-$id'),
                  primary: true,
                  label: 'Move ${_amount(context, overBy)} from ${cover.name}',
                  onPressed: () => moveMoney(
                    context,
                    month: month,
                    from: cover,
                    toCategoryId: id!,
                    amountMinor: overBy,
                  ),
                ),
              if (canMove && over && !leftOver) ...[
                LedgerChip(
                  key: Key('plan-raise-$id'),
                  primary: cover == null,
                  label: 'Raise the limit',
                  onPressed: () => adjust(totalMinor: row.actualMinor),
                ),
                LedgerChip(
                  key: Key('plan-leave-$id'),
                  label: 'Leave it',
                  onPressed: () =>
                      _leave(context, month: month, categoryId: id),
                ),
              ],
              if (canMove)
                LedgerChip(
                  key: Key('plan-adjust-$id'),
                  label: 'Adjust',
                  icon: Icons.tune,
                  onPressed: adjust,
                ),
              if (canSplit)
                LedgerChip(
                  key: Key('plan-split-$id'),
                  label: parts.isEmpty ? 'Break down' : 'Add part',
                  onPressed: () => showPartSheet(
                    context,
                    month: month,
                    budgetId: id,
                    free: free,
                    first: parts.isEmpty,
                    suggestMinor: unsplit > 0 ? unsplit : 0,
                  ),
                ),
              if (!view.isClosed)
                LedgerChip(
                  key: Key('plan-add-item-${id ?? 'none'}'),
                  label: 'Add item',
                  icon: Icons.add,
                  onPressed: () => showPlanItemSheet(
                    context,
                    month: month,
                    draft: PlanItemDraft(categoryId: id, oneOff: true),
                  ),
                ),
              if (alerts != null && id != null)
                LedgerChip(
                  key: Key('plan-warn-$id'),
                  label: 'Warn me at',
                  onPressed: () => showCategoryAlertSheet(
                    context,
                    categoryId: id,
                    name: name,
                    usedMinor: row.actualMinor,
                    plannedMinor: row.plannedMinor,
                  ),
                ),
              if (canMove)
                _MoreButton(
                  key: Key('plan-more-$id'),
                  name: name,
                  rollsOver: rollsOver,
                  onHistory: () => showBudgetHistory(
                    context,
                    month: month,
                    categoryId: id,
                    name: name,
                    nameOf: (c) => planCategoryName(c, names),
                  ),
                  onRollover: () => _rollover(
                    context,
                    month: month,
                    categoryId: id,
                    on: !rollsOver,
                  ),
                  onArchive: () => _archive(
                    context,
                    month: month,
                    categoryId: id,
                    name: name,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Archives day-to-day budget [categoryId] from [month] on, then says so
/// with Undo.
Future<void> _archive(
  BuildContext context, {
  required YearMonth month,
  required int categoryId,
  required String name,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final actions = container.read(planActionsProvider);
  final id = await actions.archiveBudget(categoryId: categoryId, month: month);
  refreshPlanIn(container);
  showNoteOn(
    messenger,
    '$name archived',
    action: 'Undo',
    onAction: () async {
      await actions.restoreBudget(id);
      refreshPlanIn(container);
    },
  );
}

/// Leaves [categoryId]'s overspend in [month] as it is: it stays on record
/// and the plan stops offering to cover it. Says so with Undo.
Future<void> _leave(
  BuildContext context, {
  required YearMonth month,
  required int categoryId,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final actions = container.read(planActionsProvider);
  await actions.setLeftOver(month, categoryId, on: true);
  refreshPlanIn(container);
  showNoteOn(
    messenger,
    'Left as is',
    action: 'Undo',
    onAction: () async {
      await actions.setLeftOver(month, categoryId, on: false);
      refreshPlanIn(container);
    },
  );
}

/// Turns rollover on or off for [categoryId] from [month] on, then says so.
Future<void> _rollover(
  BuildContext context, {
  required YearMonth month,
  required int categoryId,
  required bool on,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  await container
      .read(planActionsProvider)
      .setRollover(categoryId: categoryId, month: month, on: on);
  refreshPlanIn(container);
  showNoteOn(
    messenger,
    on ? 'What is left carries over' : 'Starts fresh each month',
  );
}

enum _More { history, rollover, archive }

/// The rest of an open budget's actions, behind one button.
class _MoreButton extends StatelessWidget {
  const _MoreButton({
    required this.name,
    required this.rollsOver,
    required this.onHistory,
    required this.onRollover,
    required this.onArchive,
    super.key,
  });

  final String name;
  final bool rollsOver;
  final VoidCallback onHistory;
  final VoidCallback onRollover;
  final VoidCallback onArchive;

  @override
  Widget build(BuildContext context) => PopupMenuButton<_More>(
    tooltip: 'More for $name',
    position: PopupMenuPosition.under,
    icon: const Icon(Icons.more_horiz),
    onSelected: (choice) => switch (choice) {
      _More.history => onHistory(),
      _More.rollover => onRollover(),
      _More.archive => onArchive(),
    },
    itemBuilder: (context) => [
      const PopupMenuItem(
        key: Key('plan-history-open'),
        value: _More.history,
        child: Text('History'),
      ),
      PopupMenuItem(
        key: const Key('plan-rollover'),
        value: _More.rollover,
        child: Text(
          rollsOver ? 'Start fresh each month' : "Roll over what's left",
        ),
      ),
      const PopupMenuItem(value: _More.archive, child: Text('Archive')),
    ],
  );
}

/// One part inside an open budget: its name, spent of its amount, and a
/// thin bar.
class _PartRow extends StatelessWidget {
  const _PartRow({
    required this.part,
    required this.name,
    required this.spentMinor,
    this.onTap,
  });

  final BudgetPart part;
  final String name;
  final int spentMinor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final over = spentMinor > part.amountMinor;
    return InkWell(
      key: Key('plan-part-${part.categoryId}'),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: _amount(context, spentMinor),
                          style: AppTypography.rowAmount(
                            theme.colorScheme.onSurface,
                          ),
                        ),
                        TextSpan(
                          text: ' of ${_amount(context, part.amountMinor)}',
                          style: theme.textTheme.bodySmall!.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ExcludeSemantics(
                child: LinearProgressIndicator(
                  value: (spentMinor / part.amountMinor).clamp(0.0, 1.0),
                  minHeight: 3,
                  color: over ? theme.colorScheme.error : colors.successText,
                  backgroundColor: colors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small title inside an open row, with an optional action at its end.
class _Cap extends StatelessWidget {
  const _Cap(this.text, {this.action});

  final String text;
  final Widget? action;

  @override
  // With an action, the row is a full touch target, its text centred where
  // it was.
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: action == null ? 10 : 2),
    child: SizedBox(
      height: action == null ? 32 : Layout.minTouch,
      child: Row(
        children: [
          Expanded(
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
          ),
          ?action,
        ],
      ),
    ),
  );
}

/// One reason a budget is over: a payee, what they took, and how that
/// compares with last month.
class _WhyLine extends StatelessWidget {
  const _WhyLine({required this.spend, this.before});

  final PayeeSpend spend;
  final PayeeSpend? before;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final b = before;
    final compared = b == null
        ? 'new'
        : spend.amountMinor > b.amountMinor
        ? '+${_amount(context, spend.amountMinor - b.amountMinor)} vs last month'
        : 'same or less than last month';
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: spend.name,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            TextSpan(
              text: ' ${_amount(context, spend.amountMinor)} · $compared',
              style: TextStyle(color: PesaColors.of(context).textMuted),
            ),
          ],
        ),
        style: theme.textTheme.bodyMedium,
      ),
    );
  }
}

/// One plan line inside an open budget: its name, when it is due or that it
/// is paid, and its amount.
class _LineRow extends StatelessWidget {
  const _LineRow({required this.progress, required this.bill, this.onTap});

  final LineProgress progress;

  /// A bill is due and gets paid; a day-to-day budget is neither.
  final bool bill;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final line = progress.line;
    final due = line.dueDate;
    final when = switch (line.source) {
      PlanLineSource.recurring =>
        due == null || !bill ? null : 'Due ${dayLabel(due)}',
      PlanLineSource.oneOff => 'One-off',
      PlanLineSource.arrears => 'Carried forward',
    };
    final sub = [?when, if (bill && progress.isPaid) 'paid'].join(' · ');
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line.billName == null
                          ? line.name
                          : '${line.billName} · ${line.name}',
                      style: theme.textTheme.bodyMedium!.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (sub.isNotEmpty)
                      Text(
                        sub,
                        style: theme.textTheme.bodySmall!.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
              Text(
                _amount(context, line.amountMinor),
                style: AppTypography.rowAmount(
                  bill && progress.isPaid
                      ? colors.textMuted
                      : theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A move this month: where from or to, how much, and Undo.
class _MoveRow extends StatelessWidget {
  const _MoveRow({
    required this.move,
    required this.into,
    required this.other,
    required this.canUndo,
  });

  final BudgetMove move;

  /// Moved into the open budget, rather than out of it.
  final bool into;

  /// The other budget's name.
  final String other;
  final bool canUndo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final id = move.id;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Row(
        children: [
          Expanded(
            child: Text(
              into ? 'From $other' : 'To $other',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          Text(
            '${into ? '+' : '−'}${_amount(context, move.amountMinor)}',
            style: AppTypography.rowAmount(
              into ? colors.successText : theme.colorScheme.onSurface,
            ),
          ),
          if (canUndo && id != null)
            TextButton(
              key: Key('plan-undo-move-$id'),
              style: TextButton.styleFrom(foregroundColor: colors.link),
              onPressed: () async {
                final container = ProviderScope.containerOf(
                  context,
                  listen: false,
                );
                await container.read(planActionsProvider).undoMove(id);
                refreshPlanIn(container);
              },
              child: const Text('Undo'),
            ),
        ],
      ),
    );
  }
}

/// A payee inside an open budget: name, how many payments, and the total.
class _PayeeRow extends StatelessWidget {
  const _PayeeRow({required this.spend, required this.onTap});

  final PayeeSpend spend;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Layout.minTouch),
        child: Row(
          children: [
            Expanded(
              child: Text(
                spend.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            Text(
              '${spend.count}×',
              style: theme.textTheme.bodySmall!.copyWith(
                color: colors.textMuted,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              _amount(context, spend.amountMinor),
              style: AppTypography.rowAmount(theme.colorScheme.onSurface),
            ),
            Icon(Icons.chevron_right, size: 18, color: colors.textMuted),
          ],
        ),
      ),
    );
  }
}

/// Spending in categories with no plan line this month, folded under one
/// row; each opens Activity or starts a budget for it.
class PlanNotInBudget extends ConsumerStatefulWidget {
  const PlanNotInBudget({required this.view, required this.names, super.key});

  final PlanView view;
  final Map<int, String> names;

  /// Categories with spending and nothing planned, the largest first.
  static List<CategoryProgress> spendingOf(PlanView view) => [
    for (final c in view.review.categories)
      if (c.lines.isEmpty && c.actualMinor > 0) c,
  ]..sort((a, b) => b.actualMinor.compareTo(a.actualMinor));

  @override
  ConsumerState<PlanNotInBudget> createState() => _PlanNotInBudgetState();
}

class _PlanNotInBudgetState extends ConsumerState<PlanNotInBudget> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final groups = PlanNotInBudget.spendingOf(widget.view);
    if (groups.isEmpty) return const SizedBox.shrink();
    final total = groups.fold<int>(0, (s, c) => s + c.actualMinor);
    final month = widget.view.plan.month;
    final payees = _open ? ref.watch(planPayeesProvider(month)).value : null;
    return _Fold(
      tapKey: const Key('plan-not-in-budget'),
      open: _open,
      onTap: () => setState(() => _open = !_open),
      header: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Not in a budget',
                style: theme.textTheme.bodyLarge!.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                groups.length == 1
                    ? '1 category'
                    : '${groups.length} categories',
                style: theme.textTheme.bodySmall!.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
        Text(
          _amount(context, total),
          style: AppTypography.rowAmount(theme.colorScheme.onSurface),
        ),
        const SizedBox(width: 4),
      ],
      children: [
        for (final c in groups)
          _UnplannedRow(
            progress: c,
            name: planCategoryName(c.categoryId, widget.names),
            payees: payees?.now[c.categoryId],
            month: month,
            canPlan: !widget.view.isClosed,
          ),
      ],
    );
  }
}

enum _UnplannedAction { transactions, budget }

class _UnplannedRow extends StatelessWidget {
  const _UnplannedRow({
    required this.progress,
    required this.name,
    required this.month,
    required this.canPlan,
    this.payees,
  });

  final CategoryProgress progress;
  final String name;
  final YearMonth month;
  final bool canPlan;
  final List<PayeeSpend>? payees;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final id = progress.categoryId;
    final who = payees ?? const <PayeeSpend>[];
    final sub = [
      for (final p in who.take(2)) p.name,
      if (who.length > 2) '+${who.length - 2}',
    ].join(', ');
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 16, top: 6, bottom: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: theme.textTheme.bodyMedium),
                  if (sub.isNotEmpty)
                    Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall!.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                ],
              ),
            ),
            Text(
              _amount(context, progress.actualMinor),
              style: AppTypography.rowAmount(theme.colorScheme.onSurface),
            ),
            const SizedBox(width: 4),
            Icon(Icons.more_vert, size: 18, color: colors.textMuted),
          ],
        ),
      ),
    );
    return PopupMenuButton<_UnplannedAction>(
      key: Key('plan-unplanned-${id ?? 'none'}'),
      tooltip: name,
      position: PopupMenuPosition.under,
      onSelected: (action) => switch (action) {
        _UnplannedAction.transactions => context.go(_activityFor(id, month)),
        _UnplannedAction.budget => showPlanItemSheet(
          context,
          month: month,
          draft: PlanItemDraft(
            categoryId: id,
            name: name,
            amountMinor: _roundUp(progress.actualMinor),
          ),
        ),
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: _UnplannedAction.transactions,
          child: Text('See transactions'),
        ),
        if (canPlan && id != null)
          const PopupMenuItem(
            value: _UnplannedAction.budget,
            child: Text('Make a budget'),
          ),
      ],
      child: row,
    );
  }

  /// Up to the next 500 shillings, so a first budget is a round figure.
  static int _roundUp(int minor) {
    const step = 50000;
    return ((minor + step - 1) ~/ step) * step;
  }
}

/// Day-to-day budgets archived by this month, folded under one row; each
/// can be restored.
class PlanArchived extends StatefulWidget {
  const PlanArchived({required this.view, required this.names, super.key});

  final PlanView view;
  final Map<int, String> names;

  @override
  State<PlanArchived> createState() => _PlanArchivedState();
}

class _PlanArchivedState extends State<PlanArchived> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final archives = widget.view.plan.archives;
    if (archives.isEmpty || widget.view.isClosed) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return _Fold(
      tapKey: const Key('plan-archived'),
      open: _open,
      onTap: () => setState(() => _open = !_open),
      header: [
        Expanded(
          child: Text(
            'Archived · ${archives.length}',
            style: theme.textTheme.bodyLarge!.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
      children: [
        for (final a in archives)
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          planCategoryName(a.categoryId, widget.names),
                          style: theme.textTheme.bodyMedium,
                        ),
                        if (a.archivedAt case final at?)
                          Text(
                            dayLabel(CalendarDate.local(at)),
                            style: theme.textTheme.bodySmall!.copyWith(
                              color: colors.textMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  LedgerChip(
                    key: Key('plan-restore-${a.id}'),
                    label: 'Restore',
                    onPressed: () async {
                      final container = ProviderScope.containerOf(
                        context,
                        listen: false,
                      );
                      await container
                          .read(planActionsProvider)
                          .restoreBudget(a.id!);
                      refreshPlanIn(container);
                    },
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A row that opens and closes the [children] under it, between dividers.
class _Fold extends StatelessWidget {
  const _Fold({
    required this.tapKey,
    required this.open,
    required this.onTap,
    required this.header,
    required this.children,
  });

  final Key tapKey;
  final bool open;
  final VoidCallback onTap;
  final List<Widget> header;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Divider(height: 1),
      Semantics(
        button: true,
        expanded: open,
        child: InkWell(
          key: tapKey,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  ...header,
                  ExcludeSemantics(
                    child: AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: Icon(
                        Icons.expand_more,
                        size: 20,
                        color: PesaColors.of(context).textMuted,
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
        duration: const Duration(milliseconds: 200),
        alignment: Alignment.topCenter,
        child: !open
            ? const SizedBox(width: double.infinity)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [...children, const SizedBox(height: 8)],
              ),
      ),
    ],
  );
}
