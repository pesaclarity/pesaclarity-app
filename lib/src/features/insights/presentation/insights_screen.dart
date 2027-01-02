import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/health/health_index.dart';
import '../../../domain/insights/findings.dart';
import '../../../domain/insights/insights_filter.dart';
import '../../../domain/insights/insights_summary.dart';
import '../../../domain/insights/leakage.dart';
import '../../../domain/insights/spending_charts.dart';
import '../../../domain/spaces/space.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/semantic_ids.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/hero_figure_card.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../ask/presentation/ask_entry.dart';
import '../../ask/presentation/ask_strings.dart';
import '../../home/application/health_index_provider.dart';
import '../../home/presentation/your_month_section.dart';
import '../../invoices/presentation/year_bank_costs_note.dart';
import '../../spaces/application/spaces_providers.dart';
import '../../wrapped/presentation/your_years_screen.dart';
import '../application/insights_providers.dart';
import '../application/insights_report.dart';
import '../application/leakage_review_providers.dart';
import '../application/month_labels.dart';
import '../application/report_sharer.dart';
import '../application/tag_totals_provider.dart';
import 'costs_and_priorities_cards.dart';
import 'health_owed.dart';
import 'health_pillar_sheet.dart';
import 'insights_filters.dart';
import 'month_look_back.dart';
import 'on_repeat_card.dart';
import 'spending_charts_card.dart';
import 'tag_totals_card.dart';

String _amount(BuildContext context, int minor) =>
    shownMoney(context, minor, withCurrency: false);

String _amountOr(bool hidden, int minor) =>
    moneyOrHidden(minor, hidden: hidden, withCurrency: false);

/// Insights tab: what should I change?
class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({this.show, super.key});

  /// The card to scroll to once the figures are in: `leakage` or `health`.
  final String? show;

  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  var _sharing = false;
  final _scroll = ScrollController();
  final _leakageKey = GlobalKey();
  final _healthKey = GlobalKey();

  /// The [InsightsScreen.show] still to scroll to.
  String? _toShow;

  @override
  void initState() {
    super.initState();
    _toShow = widget.show;
  }

  @override
  void didUpdateWidget(InsightsScreen old) {
    super.didUpdateWidget(old);
    if (widget.show != old.show) _toShow = widget.show;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls to the card asked for. The list builds lazily, so it steps
  /// down a screen at a time until the card is built.
  Future<void> _reveal() async {
    final key = switch (_toShow) {
      'leakage' => _leakageKey,
      'health' => _healthKey,
      _ => null,
    };
    _toShow = null;
    if (key == null) return;
    for (var step = 0; step < 20 && mounted; step++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final card = key.currentContext;
      if (card != null && card.mounted) {
        await Scrollable.ensureVisible(
          card,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
        return;
      }
      if (!_scroll.hasClients) continue;
      final position = _scroll.position;
      if (position.pixels >= position.maxScrollExtent) return;
      _scroll.jumpTo(
        math.min(
          position.pixels + position.viewportDimension,
          position.maxScrollExtent,
        ),
      );
    }
  }

  Future<void> _shareReport() async {
    setState(() => _sharing = true);
    try {
      final summary = await ref.read(insightsSummaryProvider.future);
      final health = await ref.read(healthIndexProvider.future);
      final tags = await ref.read(tagTotalsThisMonthProvider.future);
      final names = await ref.read(tagNamesProvider.future);
      final report = InsightsReport(
        summary: summary,
        createdAt: ref.read(clockProvider)(),
        health: health?.index,
        healthChange: health?.change,
        tags: tagSpends(tags, names),
      );
      final bytes = await ref.read(reportRendererProvider)(report);
      await ref
          .read(reportSharerProvider)
          .sharePdf(bytes, fileName: report.fileName, subject: report.title);
    } on Object {
      if (mounted) {
        showNote(context, 'The report was not made. Try again.', problem: true);
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(insightsSummaryProvider);
    // Kept listened while the tab is open so the report has them ready,
    // even when the tags card is scrolled out of view.
    ref
      ..watch(tagNamesProvider)
      ..watch(tagTotalsThisMonthProvider);

    return Scaffold(
      body: TabBody(
        child: ListView(
          controller: _scroll,
          padding: EdgeInsets.fromLTRB(
            Layout.gutter,
            Layout.tabTop,
            Layout.gutter,
            Layout.tabEnd(context),
          ),
          children: [
            TabHeader(
              'Insights',
              semanticsId: SemanticIds.titleInsights,
              actions: [
                // Accounts and money in or out, behind one icon.
                Builder(
                  builder: (context) {
                    final filter = ref.watch(insightsFilterProvider);
                    final on = filter.accountIds != null || filter.moneyIn;
                    return IconButton(
                      key: const Key('insights-filters'),
                      tooltip: 'Filters',
                      color: on ? PesaColors.of(context).link : null,
                      icon: const Icon(Icons.tune),
                      onPressed: () => showAppSheet<void>(
                        context: context,
                        builder: (_) => const SheetBody(
                          title: 'Filters',
                          children: [InsightsFilterBar()],
                        ),
                      ),
                    );
                  },
                ),
                // Shares the report straight away.
                IconButton(
                  tooltip: 'Export monthly report as PDF',
                  onPressed: summary.hasValue && !_sharing
                      ? _shareReport
                      : null,
                  icon: _sharing
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator.adaptive(
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(Icons.file_download_outlined),
                ),
                const AmountsEye(),
              ],
            ),
            // A new filter keeps the page as it was until its figures come.
            ...switch (summary) {
              AsyncValue(hasValue: true, :final value?) => _insights(value),
              AsyncError() => [
                ErrorView(
                  'Insights could not load.',
                  onRetry: () => ref.invalidate(insightsSummaryProvider),
                ),
              ],
              _ => [const LoadingView(inList: true)],
            },
          ],
        ),
      ),
    );
  }

  bool get _showsThisMonth {
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final time = ref.watch(insightsFilterProvider).time;
    return time.shownMonth(today) == today.yearMonth;
  }

  List<Widget> _insights(InsightsSummary summary) {
    if (_toShow != null && summary.hasData) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_reveal()));
    }
    // With no data and the filter as it opens, the setup card leads; once
    // the time has been stepped, the arrows stay so it can step back.
    final stepped = ref.watch(insightsFilterProvider) != const InsightsFilter();
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final filter = ref.watch(insightsFilterProvider);
    final period = timeNames(filter.time, today).current;
    // The days shown, whatever the period: not the month they end in.
    final totals = ref.watch(insightsWindowTotalsProvider).value;
    // Ledger: the period first, then one big figure, then lines.
    return [
      if (summary.hasData || stepped) const MonthArrows(),
      if (summary.hasData && totals != null)
        HeroFigureCard(
          key: const Key('insights-hero'),
          label: filter.moneyIn
              ? 'Money in · ${period.toLowerCase().startsWith('this') ? period.toLowerCase() : period}'
              : 'Money out · ${period.toLowerCase().startsWith('this') ? period.toLowerCase() : period}',
          figure:
              'KES ${wholeAmount(filter.moneyIn ? totals.incomeMinor : totals.spendingMinor + totals.feesMinor)}',
          caption: filter.moneyIn
              ? null
              : '${shownMoney(context, totals.incomeMinor)} in · '
                    '${shownMoney(context, totals.feesOnlyMinor)} in fees',
          showEye: false,
        ),
      if (!summary.hasData)
        const _EmptyCard()
      else ...[
        SpendingChartsSection(trend: summary.trend),
        const SizedBox(height: Layout.cardGap),
        KeyedSubtree(key: _leakageKey, child: _LeakageCard(summary)),
        SectionTitle('Financial health', key: _healthKey),
        const _HealthCard(),
      ],
      // On hand, runway and the month-end forecast are about now, so they
      // show only while the current month is shown.
      if (_showsThisMonth) ...[
        const SectionTitle('Your month'),
        const YourMonthSection(),
      ],
      if (summary.hasData) const OnRepeatSection(),
      const YourYearsTile(),
      if (summary.hasData) ...[
        const MonthLookBackSection(),
        const _FindingsSection(),
        const MonthLookBackLists(),
        if (summary.current.leakage.costsMinor != 0) ...[
          const SectionTitle('Financial costs'),
          FinancialCostsCard(summary),
        ],
        if (ref.watch(activeSpaceProvider).kind == SpaceKind.personal) ...[
          const SectionTitle('Spending priorities'),
          const PrioritiesCard(),
        ],
      ],
      const YearBankCostsSection(),
      const TagTotalsSection(),
    ];
  }
}

/// This month's changes against the same days of last month; each opens
/// the transactions behind it.
class _FindingsSection extends ConsumerWidget {
  const _FindingsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final findings = ref.watch(findingsProvider).value ?? const <Finding>[];
    if (findings.isEmpty) return const SizedBox.shrink();
    final names = ref.watch(categoryNamesProvider).value ?? const {};
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final time = timeNames(ref.watch(insightsFilterProvider).time, today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Changes'),
        Card(
          child: Column(
            children: [
              for (final (i, f) in findings.indexed) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  key: Key('finding-$i'),
                  title: Text(
                    findingTitle(
                      f,
                      names,
                      hidden: AmountsHidden.of(context),
                      time: time,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        findingDetail(
                          f,
                          hidden: AmountsHidden.of(context),
                          time: time,
                        ),
                      ),
                      if (f
                          case CategoryFinding(
                            slice: CategorySlice(:final categoryId),
                          )
                          when names[categoryId] != null)
                        AskAboutLink(
                          AskStrings.askAboutThisMonth(names[categoryId]!),
                          categoryId: categoryId,
                          month: today.yearMonth,
                        ),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () =>
                      context.go(AppRoutes.activityWith(f.filterFor(today))),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

const _thisMonth = (current: 'This month', previous: 'last month');

/// `so far` while the time is under way, `in November` once it is over.
String _soFar(TimeNames time) =>
    time.current.startsWith('This') ? 'so far' : 'in ${time.current}';

/// "Food up 2,300 on last month", "Fees 1,200 so far", for [time].
String findingTitle(
  Finding f,
  Map<int, String> names, {
  bool hidden = false,
  TimeNames time = _thisMonth,
}) => switch (f) {
  CategoryFinding(:final slice, :final changeMinor) =>
    '${sliceLabel(slice, names)} ${changeMinor > 0 ? 'up' : 'down'} '
        '${_amountOr(hidden, changeMinor.abs())} on ${time.previous}',
  FeesFinding(:final nowMinor) =>
    'Fees ${_amountOr(hidden, nowMinor)} ${_soFar(time)}',
  IncomeFinding(:final nowMinor) =>
    'Money in ${_amountOr(hidden, nowMinor)} ${_soFar(time)}',
};

/// "22,800 so far this month", "300 more than last month", for [time].
String findingDetail(
  Finding f, {
  bool hidden = false,
  TimeNames time = _thisMonth,
}) => switch (f) {
  CategoryFinding(:final nowMinor) =>
    time.current.startsWith('This')
        ? '${_amountOr(hidden, nowMinor)} so far '
              '${time.current.toLowerCase()}'
        : '${_amountOr(hidden, nowMinor)} in ${time.current}',
  _ => switch (f.changeMinor) {
    0 => 'Same as ${time.previous}',
    > 0 => '${_amountOr(hidden, f.changeMinor)} more than ${time.previous}',
    _ => '${_amountOr(hidden, -f.changeMinor)} less than ${time.previous}',
  },
};

/// Before anything is read: one button, to choose the accounts. A
/// statement to import is in the + menu.
class _EmptyCard extends StatelessWidget {
  const _EmptyCard();

  @override
  Widget build(BuildContext context) => EmptyAction(
    icon: Icons.insights_outlined,
    title: 'No insights yet',
    line: 'Shows once transactions come in.',
    action: 'Import a statement',
    actionKey: const Key('insights-import'),
    onAction: () => context.push(AppRoutes.importStatement),
  );
}

class _LeakageCard extends StatelessWidget {
  const _LeakageCard(this.summary);

  final InsightsSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final current = summary.current;
    final chips = [
      for (final g in current.leakage.groups)
        if (g.amountMinor != 0) g,
    ];
    final share = current.leakageShareBasisPoints;
    final previous = summary.previous;
    final sentence = leakageSentence(
      summary,
      previousMonthName: previous == null ? null : monthName(previous.month),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Leakage in ${monthName(current.month)}',
              style: theme.textTheme.bodyMedium!.copyWith(
                color: colors.textMuted,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 10,
              children: [
                Text(
                  _amount(context, current.leakageMinor),
                  style: AppTypography.headlineFigure(
                    theme.colorScheme.onSurface,
                  ),
                ),
                if (share != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '${percentLabel(share)} of income',
                      style: theme.textTheme.labelLarge!.copyWith(
                        color: colors.link,
                      ),
                    ),
                  ),
              ],
            ),
            if (sentence.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(sentence, style: theme.textTheme.bodyMedium),
            ],
            // Only the groups with something in them; none, no row.
            if (chips.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final g in chips)
                    Chip(
                      label: Text(
                        '${g.label} ${_amount(context, g.amountMinor)}',
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                ],
              ),
            ],
            const _ReviewLink(),
          ],
        ),
      ),
    );
  }
}

/// What the leakage rules found, when anything waits for review.
class _ReviewLink extends ConsumerWidget {
  const _ReviewLink();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = ref.watch(leakageReviewProvider).value ?? const [];
    if (waiting.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          key: const Key('leakage-review'),
          onPressed: () => context.push(AppRoutes.leakageReview),
          child: Text('Review ${waiting.length} potential'),
        ),
      ),
    );
  }
}

/// A labelled amount over a bar scaled to [fraction] of the full width.
class _BarRow extends StatelessWidget {
  const _BarRow({
    required this.label,
    required this.value,
    required this.fraction,
    required this.color,
  });

  final String label;
  final String value;
  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
              Text(
                value,
                style: AppTypography.rowAmount(theme.colorScheme.onSurface),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: fraction.clamp(0, 1),
              minHeight: 8,
              color: color,
              backgroundColor: colors.border,
            ),
          ),
        ],
      ),
    );
  }
}

/// The line under the health score naming what it leaves out, as Net
/// worth names it; null when nothing is left out.
String? healthWithout(List<String> leftOut) => switch (leftOut.length) {
  0 => null,
  1 => 'Without ${leftOut.single}',
  final n => 'Without $n items',
};

/// [healthWithout] under the score, muted; nothing when nothing is left
/// out.
class HealthWithoutLine extends StatelessWidget {
  const HealthWithoutLine(this.leftOut, {super.key});

  final List<String> leftOut;

  @override
  Widget build(BuildContext context) {
    final without = healthWithout(leftOut);
    if (without == null) return const SizedBox.shrink();
    return Text(
      without,
      key: const Key('health-without'),
      style: Theme.of(context).textTheme.bodySmall!
          .copyWith(color: PesaColors.of(context).textMuted),
    );
  }
}

class _HealthCard extends ConsumerWidget {
  const _HealthCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final health = ref.watch(healthIndexProvider).value;
    if (health == null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(Layout.cardPadding),
          child: Text(
            'Your score shows once a full month of transactions has been '
            'read.',
            style: theme.textTheme.bodyMedium!.copyWith(
              color: colors.textMuted,
            ),
          ),
        ),
      );
    }
    final index = health.index;
    final action = index.bestAction;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${monthName(index.month)} ${index.month.year}',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${index.band.label}.'
                        '${healthChangeSentence(health.change)}',
                        style: theme.textTheme.bodyMedium,
                      ),
                      // What the score could not count, as Net worth
                      // says it (HX-31).
                      HealthWithoutLine(health.leftOut),
                    ],
                  ),
                ),
                Text(
                  '${index.score}',
                  semanticsLabel: 'Score ${index.score} of 100',
                  style: AppTypography.headlineFigure(
                    theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
            for (final pillar in HealthPillar.values) ...[
              const SizedBox(height: 6),
              // One button, named by its row, for screen readers.
              MergeSemantics(
                child: InkWell(
                  key: Key('pillar-${pillar.name}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => showHealthPillar(context, index, pillar),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: _BarRow(
                      label: pillar.label,
                      value: '${pillarPoints(index, pillar)} of 25',
                      fraction: index.pillarCentipoints(pillar) / 2500,
                      color: pillar == index.weakestPillar
                          ? colors.link
                          : colors.textMuted,
                    ),
                  ),
                ),
              ),
            ],
            // Beside the score, never in it (L-5).
            const HealthOwedRow(),
            if (action != null) ...[
              const SizedBox(height: 16),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.selected,
                  borderRadius: BorderRadius.circular(Layout.panelRadius),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(Layout.cardPadding),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'What helps most',
                        style: theme.textTheme.titleSmall,
                      ),
                      const SizedBox(height: 4),
                      Text(action.message, style: theme.textTheme.bodyMedium),
                      const SizedBox(height: 4),
                      Text(
                        action.gainPoints == 1
                            ? 'Adds up to 1 point.'
                            : 'Adds up to ${action.gainPoints} points.',
                        style: theme.textTheme.bodyMedium!.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
