import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/home/home_period.dart';
import '../../../domain/home/safe_calculation.dart';
import '../../../domain/ledger/activity_feed.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/hero_figure_card.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/marks.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../activity/presentation/add_transaction_sheet.dart';
import '../../balances/application/balance_actions.dart';
import '../../balances/presentation/balance_text.dart';
import '../../habits/presentation/within_daily_amount_widgets.dart';
import '../../review/presentation/review_spike_card.dart';
import '../../settings/application/week_start_provider.dart';
import '../../support/presentation/support_card.dart';
import '../../wrapped/presentation/your_years_screen.dart';
import '../application/home_period_providers.dart';
import '../application/home_safe_provider.dart';
import '../application/things_to_sort_provider.dart';
import '../application/upcoming_bills_provider.dart';
import 'cash_below_zero_card.dart';
import 'home_cards.dart';
import 'needs_you_card.dart';
import 'pattern_cards.dart';
import 'reported_issues_screens.dart';
import 'safe_withheld_card.dart';

/// Text sizes from which Home's three figures stack, label then amount,
/// so none is cut. They stack at any size when one is too wide for its
/// third of the card, as on a narrow phone.
const _stackFromScale = 1.3;

/// The space between Home's three figures side by side.
const _figureGap = 8.0;

/// Home for a personal space, top to bottom: the period's tabs, money in
/// and out with the fees in it, safe to spend today, the way to the rest
/// of this month, real problems on their own, one row for things to sort,
/// what is coming up and charts (closed). Transactions day by day are
/// Activity's, not Home's.
class PersonalHome extends ConsumerWidget {
  const PersonalHome({required this.today, super.key});

  final CalendarDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Loads the week's first day, which Insights and the weekly habits use.
    ref.watch(weekStartControllerProvider);
    final view = ref.watch(homeSincePaydayViewProvider).value;
    final things = ref.watch(thingsToSortProvider);
    final over = ref.watch(overBudgetAlertsProvider);
    final bills = ref.watch(upcomingBillsProvider).value ?? const [];
    final isNew = view != null && !view.hasRecords;

    Widget pad(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
      child: child,
    );
    // Ledger (approved 2026-12-17): one big figure, then lines.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Thanks a gift as its message comes in; the card that asks is in
        // Things to sort.
        pad(
          SupportHomeCard(
            moneyTight: ref.watch(homeMoneyTightProvider),
            thanksOnly: true,
          ),
        ),
        const _SafeToday(),
        const SizedBox(height: 6),
        const WithinDailyAmountCard(),
        const LedgerHair(),
        // Issues the person reported: one line, below Safe to spend.
        const OpenIssuesBanner(),
        // Real problems, each on its own.
        pad(const CashBelowZeroCard()),
        pad(const WhatWasThisCard()),
        pad(const ReviewSpikeCard()),
        // Before anything is read, how to start, in place of three zeros:
        // an empty section takes space (Ledger).
        if (isNew) ...[
          pad(const _NewUserCard()),
          const LedgerHair(),
        ] else ...[
          LedgerSection(
            view?.sincePayday ?? false ? 'Since payday' : 'This month',
            note: view == null
                ? null
                : view.sincePayday
                ? '${shortDate(view.span.first)} – ${shortDate(view.span.last)}'
                : '1 – ${shortDate(view.span.last)}',
          ),
          _InOutCard(view: view),
          const LedgerHair(),
        ],
        if (things.isNotEmpty)
          LedgerRow(
            key: const Key('home-things-to-sort'),
            icon: Icons.checklist_rounded,
            tone: things.any((t) => t.group == SortGroup.needsYou)
                ? PesaColors.of(context).warning
                : null,
            title: 'Things to sort (${things.length})',
            subtitle: sortSummary(things),
            onTap: () => context.push(AppRoutes.thingsToSort),
          ),
        for (final alert in over) ...[
          if (things.isNotEmpty || alert != over.first)
            const LedgerHair(indent: true),
          LedgerRow(
            key: Key('home-over-${alert.categoryId}'),
            icon: Icons.warning_amber_rounded,
            tone: Theme.of(context).colorScheme.error,
            title: alert.name,
            subtitle:
                'Over by ${shownMoney(context, alert.usedMinor - alert.plannedMinor)} this month',
            onTap: () => context.go(AppRoutes.plan),
          ),
        ],
        if (things.isNotEmpty || over.isNotEmpty) const LedgerHair(),
        HomeComingUp(bills: bills, today: today),
        const ForYouShelf(),
        pad(const YourWeekCard()),
        pad(const YourYearHomeCard()),
        // Routine checks, once, at the foot (mockup 01 B).
        const FinancialHealthCard(),
      ],
    );
  }
}

/// Money in, Money out and Difference since payday (or this month without
/// a regular income), then the fees in Money out. Each figure opens the
/// same days in Activity for its direction.
class _InOutCard extends StatelessWidget {
  const _InOutCard({required this.view});

  final HomePeriodView? view;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final sums = view?.sums ?? const InOut();
    final label = theme.textTheme.bodySmall!.copyWith(color: colors.textMuted);
    final largeText =
        MediaQuery.textScalerOf(context).scale(1) >= _stackFromScale;
    final span = view?.span;
    final figures = [
      ('Money in', sums.inMinor, colors.successText, ActivityType.moneyIn),
      ('Money out', sums.outMinor, onSurface, ActivityType.spending),
      ('Difference', sums.differenceMinor, onSurface, ActivityType.all),
    ];
    Widget figure(int minor, Color color, {bool signed = false}) => FigureText(
      '${signed && minor > 0 ? '+' : ''}${shownMoney(context, minor)}',
      style: AppTypography.amount(size: 19, color: color),
    );
    // Fees under money out, in red, opening the period's fees (Ledger).
    Widget fees() => InkWell(
      onTap: span == null
          ? null
          : () => context.go(
              AppRoutes.activityWith(
                ActivityFilter(
                  type: ActivityType.fees,
                  from: span.first,
                  to: span.last,
                ),
              ),
            ),
      // A full touch target, the text where it was.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Layout.minTouch),
        child: Align(
          alignment: AlignmentDirectional.topStart,
          widthFactor: 1,
          child: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${shownMoney(context, sums.feesMinor)} fees',
              key: const Key('home-fees'),
              style: theme.textTheme.bodyMedium!.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ),
      ),
    );
    // Each figure opens Activity for the period, for its direction.
    Widget open(String name, ActivityType type, Widget child) => InkWell(
      key: Key('home-figure-${type.name}'),
      borderRadius: BorderRadius.circular(8),
      onTap: span == null
          ? null
          : () => context.go(
              AppRoutes.activityWith(
                ActivityFilter(type: type, from: span.first, to: span.last),
              ),
            ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: child,
      ),
    );
    return KeyedSubtree(
      key: const Key('home-in-out'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(ledgerGutter, 4, ledgerGutter, 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final third = (constraints.maxWidth - 2 * _figureGap) / 3;
            final stack =
                largeText ||
                figures.any(
                  (f) =>
                      FigureText.numberWidth(
                        context,
                        shownMoney(context, f.$2),
                        AppTypography.amount(size: 19, color: f.$3),
                      ) >
                      third,
                );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (stack)
                  for (final (name, minor, color, type) in figures)
                    open(
                      name,
                      type,
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Expanded(child: Text(name, style: label)),
                          const SizedBox(width: 12),
                          // As wide as it needs, leaving the label its
                          // longest word.
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: math.max(
                                0,
                                constraints.maxWidth -
                                    12 -
                                    RowName.widestWord(context, name, label),
                              ),
                            ),
                            child: figure(minor, color),
                          ),
                        ],
                      ),
                    )
                else
                  // A table so the hairlines between the figures run the
                  // full height without measuring intrinsics.
                  Table(
                    columnWidths: const {
                      0: FlexColumnWidth(),
                      1: FixedColumnWidth(1),
                      2: FlexColumnWidth(),
                      3: FixedColumnWidth(1),
                      4: FlexColumnWidth(),
                    },
                    children: [
                      TableRow(
                        children: [
                          for (final (i, (name, minor, color, type))
                              in figures.indexed) ...[
                            if (i > 0)
                              TableCell(
                                verticalAlignment:
                                    TableCellVerticalAlignment.fill,
                                child: ColoredBox(color: colors.border),
                              ),
                            Padding(
                              padding: EdgeInsetsDirectional.only(
                                start: i == 0 ? 0 : _figureGap / 2,
                                end: i == 2 ? 0 : _figureGap / 2,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  open(
                                    name,
                                    type,
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(name, style: label),
                                        figure(
                                          minor,
                                          color,
                                          signed: type == ActivityType.all,
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (type == ActivityType.spending &&
                                      sums.feesMinor != 0)
                                    fees(),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                if (stack && sums.feesMinor != 0) fees(),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Safe to spend today, Home's lead figure: today's amount, large, and
/// about how much a day for how many days under it, with the eye that
/// hides amounts. Tapping it opens the calculation in place (Ledger), with
/// the way to the full calculation and its records.
class _SafeToday extends ConsumerStatefulWidget {
  const _SafeToday();

  @override
  ConsumerState<_SafeToday> createState() => _SafeTodayState();
}

class _SafeTodayState extends ConsumerState<_SafeToday> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final safe = ref.watch(homeSafeProvider);
    final monthly = safe.monthly;
    final usual = monthly == null ? safe.usual : null;
    final untilNext = usual == null ? safe.untilNext : null;
    final int amount;
    final String line;
    final bool below;
    // The lead figure in whole shillings (Ledger).
    String whole(int minor) => 'KES ${wholeAmount(minor)}';
    // About: whole shillings, never cents.
    String about(int daily, int days) =>
        'About ${shownMoney(context, daily ~/ 100 * 100, withCurrency: false)} a day for '
        '${days == 1 ? '1 day' : '$days days'}';
    if (usual != null) {
      below = usual.belowZero;
      amount = below ? usual.onHandMinor : usual.leftTodayMinor;
      line = below ? BalanceText.belowZero : 'Based on your usual spending';
    } else if (untilNext != null && untilNext.withoutRate.isNotEmpty) {
      // On hand leaves an account out for want of a rate: no figure from
      // part of the money (D-30).
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
        child: SafeWithheldCard(withoutRate: untilNext.withoutRate),
      );
    } else if (untilNext != null && untilNext.balanceUnknown) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: ledgerGutter),
        child: HeroFigureCard(
          key: Key('home-safe'),
          label: 'Safe to spend today',
          caption: BalanceText.safeNeedsBalance,
          showEye: false,
        ),
      );
    } else if (untilNext != null) {
      below = untilNext.belowZero;
      amount = below ? untilNext.onHandMinor : untilNext.leftTodayMinor;
      line = below
          // Fuliza owed always counts (D-3); with Track Fuliza off the
          // line does not name it.
          ? (untilNext.fulizaOwedMinor > 0 && ref.watch(fulizaShownProvider)
                ? BalanceText.belowZeroFuliza
                : BalanceText.belowZero)
          : about(untilNext.dailyMinor, untilNext.days);
    } else if (monthly != null) {
      final onHand = monthly.onHandMinor;
      below = onHand != null && onHand < 0;
      amount = below ? onHand : monthly.leftTodayMinor;
      final days = monthly.weekdaysLeft + monthly.weekendDaysLeft;
      // Held to On hand less the bills when that is less (audit SB-3).
      final left = monthly.leftToSpreadMinor;
      line = below
          ? BalanceText.belowZero
          : monthly.leftThisMonthMinor <= 0
          ? (monthly.payCycle
                ? "This pay cycle's day-to-day budget is used up"
                : "This month's day-to-day budget is used up")
          : [
              about(days <= 0 ? left : left ~/ days, days <= 0 ? 1 : days),
              // A pay cycle runs to the next payday (mockup 27 C).
              if (monthly.payCycle && monthly.periodLast != null)
                'to payday by ${shortDate(monthly.periodLast!.addDays(1))}',
            ].join(', ');
    } else {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: ledgerGutter),
        child: HeroFigureCard(
          key: Key('home-safe'),
          label: 'Safe to spend today',
          caption: 'Needs your messages and a budget in Plan.',
          showEye: false,
        ),
      );
    }
    final lines = usual != null
        ? usualLines(usual)
        : untilNext != null
        ? untilNextLines(untilNext).lines
        : monthlyLines(monthly!);
    // Today's lead figure, with the eye that hides every amount.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
          child: Semantics(
            expanded: _open,
            child: HeroFigureCard(
              key: const Key('home-safe'),
              label: 'Safe to spend today',
              figure: whole(amount),
              caption: line,
              // The eye is in the top bar (Ledger).
              showEye: false,
              belowZero: below,
              onTap: () => setState(() => _open = !_open),
            ),
          ),
        ),
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: _open
              ? _CalculationLines(lines: lines)
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// Safe to spend's calculation, opened under the figure: each line Home
/// worked out, then the way to the full calculation with its records
/// (mockup 08 B).
class _CalculationLines extends StatelessWidget {
  const _CalculationLines({required this.lines});

  final List<CalcLine> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = PesaColors.of(context).textMuted;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
      child: Column(
        key: const Key('home-calculation-lines'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, l) in lines.indexed)
            LabelValueRow(
              label: l.op.isEmpty ? l.label : '${l.op} ${l.label}',
              value: l.op == '÷'
                  ? '${l.minor}'
                  : shownMoney(context, l.minor, withCurrency: false),
              strong: i == lines.length - 1,
            ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              key: const Key('home-calculation'),
              style: TextButton.styleFrom(
                foregroundColor: PesaColors.of(context).link,
                minimumSize: const Size(0, Layout.minTouch),
              ),
              onPressed: () => context.push(AppRoutes.calculation),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Full calculation', style: theme.textTheme.labelLarge),
                  Icon(Icons.chevron_right, size: 18, color: muted),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Nothing read yet: how to start, with reading messages as
/// the main button and adding one by hand under it.
class _NewUserCard extends StatelessWidget {
  const _NewUserCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      key: const Key('home-new-user'),
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'No transactions yet',
              style: theme.textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('home-read-messages'),
            onPressed: () => context.go(AppRoutes.myAccounts),
            child: const Text('Read my messages'),
          ),
          const SizedBox(height: 8),
          TextButton(
            key: const Key('home-add-by-hand'),
            onPressed: () => showAddTransactionSheet(context),
            child: const Text('Add by hand'),
          ),
        ],
      ),
    );
  }
}
