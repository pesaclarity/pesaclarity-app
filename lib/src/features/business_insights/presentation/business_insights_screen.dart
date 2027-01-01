import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/books/business_report.dart';
import '../../../domain/enums.dart';
import '../../../domain/stock/stock.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/semantic_ids.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../currency/application/currency_controller.dart';
import '../../sales/presentation/pay_sheet.dart';
import '../../tax/application/tax_providers.dart';
import '../application/business_report_providers.dart';

/// The period the business's Insights shows, kept while the app is open so
/// Full records and Make a report start from it.
final insightsRangeProvider =
    NotifierProvider<InsightsRangeController, ReportRange>(
      InsightsRangeController.new,
    );

class InsightsRangeController extends Notifier<ReportRange> {
  @override
  ReportRange build() => ReportRange.thisMonth;

  void set(ReportRange range) => state = range;
}

/// A business's Insights (Ledger): how it is doing this month, last month
/// or over 3 months, profit as the one big figure and the rest as lines,
/// with Full records at the top.
class BusinessInsightsScreen extends ConsumerWidget {
  const BusinessInsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final range = ref.watch(insightsRangeProvider);
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final period = periodFor(range, today);
    final loaded = ref.watch(businessReportProvider(period));
    final report = loaded.value;
    final hidden = AmountsHidden.of(context);
    String plain(int minor) =>
        moneyOrHidden(minor, hidden: hidden, withCurrency: false);

    Widget gutter(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
      child: child,
    );
    return Scaffold(
      body: TabBody(
        // Lines run to the screen's edges; each keeps the gutter itself.
        child: ListView(
          padding: EdgeInsets.only(
            top: Layout.tabTop,
            bottom: Layout.tabEnd(context),
          ),
          children: [
            gutter(
              TabHeader(
                'Insights',
                semanticsId: SemanticIds.titleBusinessInsights,
                actions: [
                  PillButton(
                    key: const Key('insights-full-records'),
                    label: 'Full records',
                    onPressed: () => context.push(AppRoutes.fullRecords),
                  ),
                  const AmountsEye(),
                ],
              ),
            ),
            gutter(
              RangeMenu(
                selected: range,
                onSelected: (r) =>
                    ref.read(insightsRangeProvider.notifier).set(r),
              ),
            ),
            if (report == null && loaded.hasError)
              gutter(
                ErrorView(
                  'Your figures could not load.',
                  onRetry: () => ref.invalidate(businessReportProvider(period)),
                ),
              )
            else if (report == null)
              const LoadingView(inList: true)
            else ...[
              // Ledger: profit is the one big figure; the rest are lines.
              _Profit(report, range: range, plain: plain),
              if (report.byWay.isNotEmpty) _HowPeoplePay(report, plain: plain),
              if (report.bestSellers.isNotEmpty)
                _BestSellers(report, plain: plain),
              if (report.byWeekday.any((v) => v > 0))
                _SalesByDay(
                  report.byWeekday,
                  bestDayWaits: _salesDays(report) < bestDayAfterSalesDays,
                ),
              if (report.insights.isNotEmpty) _Sentences(report.insights),
              const SizedBox(height: 12),
              const _TaxRow(),
              const LedgerHair(indent: true),
              LedgerRow(
                key: const Key('insights-share-report'),
                icon: Icons.description_outlined,
                title: 'Reports',
                subtitle: 'Share a report as a PDF',
                onTap: () => context.push(AppRoutes.makeReport),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The days in [report]'s period that have sales.
int _salesDays(BusinessReport report) =>
    report.byDay.where((sold) => sold > 0).length;

/// This month, Last month and 3 months, and Choose dates with [onCustom], as
/// a drop-down keyed `range`. Its rows are keyed `range-<name>` and
/// `range-dates`.
class RangeMenu extends StatelessWidget {
  const RangeMenu({
    required this.selected,
    required this.onSelected,
    this.custom = false,
    this.onCustom,
    super.key,
  });

  final ReportRange? selected;
  final ValueChanged<ReportRange> onSelected;

  /// Whether "Choose dates" is the one chosen.
  final bool custom;

  /// Opens the dates to choose, each time "Choose dates" is chosen.
  final VoidCallback? onCustom;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: ChoiceMenu<ReportRange?>(
      key: const Key('range'),
      name: 'Period',
      options: [
        for (final r in ReportRange.values) (r, r.label),
        if (onCustom != null) (null, 'Choose dates'),
      ],
      value: custom ? null : selected,
      itemKey: (r) => Key('range-${r?.name ?? 'dates'}'),
      onChanged: (r) => r == null ? onCustom?.call() : onSelected(r),
    ),
  );
}

/// Profit for the period, as the screen's one figure, with what came in
/// and went out and how it compares under it.
class _Profit extends ConsumerWidget {
  const _Profit(this.report, {required this.range, required this.plain});

  final BusinessReport report;
  final ReportRange range;
  final String Function(int minor) plain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pnl = report.pnl;
    final profit = pnl.profitMinor;
    final before = report.previousProfitMinor;
    final onlySales = pnl.incomeMinor == report.salesMinor;
    final compared = profitComparison(
      profit: profit,
      before: before,
      hasIncome: pnl.income.isNotEmpty,
      previousLabel: report.previousLabel,
      plain: plain,
    );
    final label = switch (range) {
      ReportRange.thisMonth => 'Profit this month',
      ReportRange.lastMonth => 'Profit last month',
      ReportRange.threeMonths => 'Profit over 3 months',
    };
    return LedgerHero(
      key: const Key('insights-profit'),
      label: label,
      minor: profit,
      currency: ref.watch(baseCurrencyProvider),
      belowZero: profit < 0,
      caption: [
        '${onlySales ? 'Sales' : 'Revenue'} ${plain(pnl.incomeMinor)}',
        'costs ${plain(pnl.costsMinor)}',
        ?compared,
      ].join(' · '),
    );
  }
}

/// The colour of [way]'s part of the split, as Today's split draws it.
Color _wayColor(BuildContext context, SalePaymentMethod way) {
  final colors = PesaColors.of(context);
  return switch (way) {
    SalePaymentMethod.cash => Theme.of(context).colorScheme.onSurface,
    SalePaymentMethod.mpesa => colors.success,
    SalePaymentMethod.credit => colors.warning,
    SalePaymentMethod.bank => colors.link,
  };
}

/// Sales by way of paying: one bar split by way, then each way with its
/// colour and amount.
class _HowPeoplePay extends StatelessWidget {
  const _HowPeoplePay(this.report, {required this.plain});

  final BusinessReport report;
  final String Function(int minor) plain;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final total = report.salesMinor;
    final ways = report.byWay.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Column(
      key: const Key('insights-ways'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LedgerSection('Payment methods'),
        Padding(
          padding: const EdgeInsets.fromLTRB(ledgerGutter, 10, ledgerGutter, 4),
          child: ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 6,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, MapEntry(:key, :value)) in ways.indexed) ...[
                      if (i > 0) const SizedBox(width: 2),
                      Expanded(
                        flex: total <= 0
                            ? 1
                            : (value * 1000 / total).round().clamp(1, 1000),
                        child: ColoredBox(color: _wayColor(context, key)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        for (final MapEntry(:key, :value) in ways)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: ledgerGutter,
              vertical: 7,
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _wayColor(context, key),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    methodLabel(key),
                    style: theme.textTheme.bodyMedium!.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FigureText(
                  plain(value),
                  style: AppTypography.rowAmount(theme.colorScheme.onSurface),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _BestSellers extends StatelessWidget {
  const _BestSellers(this.report, {required this.plain});

  final BusinessReport report;
  final String Function(int minor) plain;

  String _detail(SoldLine s) {
    final unit = s.unit;
    final q = quantityText(s.quantityMilli);
    final sold = unit == null ? q : '$q ${unitFor(unit, s.quantityMilli)}';
    if (s.service) return '$sold · no stock';
    if (s.quantityMilli <= 0) return sold;
    final each = (s.profitMinor * 1000 / s.quantityMilli).round();
    return unit == null
        ? '$sold · profit ${plain(each)} each'
        : '$sold · profit ${plain(each)} / $unit';
  }

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('insights-best-sellers'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const LedgerSection('Best sellers'),
      for (final (i, s) in report.bestSellers.indexed) ...[
        if (i > 0) const LedgerHair(),
        LedgerRow(
          title: s.service ? '${s.name} (service)' : s.name,
          subtitle: _detail(s),
          value: plain(s.amountMinor),
        ),
      ],
    ],
  );
}

class _SalesByDay extends StatelessWidget {
  const _SalesByDay(this.byWeekday, {required this.bestDayWaits});

  /// Monday first.
  final List<int> byWeekday;

  /// Whether there are too few days of sales yet to name the best day.
  final bool bestDayWaits;

  static const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _names = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  /// The tallest bar.
  static const _height = 60.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final most = byWeekday.fold(0, (m, v) => v > m ? v : m);
    final best = byWeekday.indexOf(most);
    return Column(
      key: const Key('insights-by-day'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerSection('Sales by day', note: bestDayWaits ? null : _names[best]),
        Padding(
          padding: const EdgeInsets.fromLTRB(ledgerGutter, 6, ledgerGutter, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < 7; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    label: _names[i],
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 38),
                          child: Container(
                            height: most <= 0
                                ? 2
                                : 2 + (_height - 2) * byWeekday[i] / most,
                            decoration: BoxDecoration(
                              color: i == best
                                  ? colors.link
                                  : byWeekday[i] > 0
                                  ? theme.colorScheme.onSurface
                                  : colors.selected,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          _letters[i],
                          style: theme.textTheme.labelSmall!.copyWith(
                            color: i == best
                                ? theme.colorScheme.onSurface
                                : colors.textMuted,
                            fontWeight: i == best ? FontWeight.w700 : null,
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
        if (bestDayWaits)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              ledgerGutter,
              12,
              ledgerGutter,
              0,
            ),
            child: Text(
              'Your best day shows after two weeks of sales.',
              style: theme.textTheme.bodySmall!.copyWith(
                color: colors.textMuted,
              ),
            ),
          ),
      ],
    );
  }
}

/// What the figures say, each a line.
class _Sentences extends StatelessWidget {
  const _Sentences(this.lines);

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const Key('insights-sentences'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LedgerSection('Highlights'),
        for (final (i, l) in lines.indexed) ...[
          if (i > 0) const LedgerHair(),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: ledgerGutter,
              vertical: 12,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsetsDirectional.only(top: 7, end: 12),
                  decoration: BoxDecoration(
                    color: PesaColors.of(context).link,
                    shape: BoxShape.circle,
                  ),
                ),
                Expanded(child: Text(l, style: theme.textTheme.bodyLarge)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// What the business may owe in tax, opening the Tax screen.
class _TaxRow extends ConsumerWidget {
  const _TaxRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owed = ref.watch(taxViewProvider).value?.owedMinor;
    return LedgerRow(
      key: const Key('insights-tax'),
      icon: Icons.account_balance_outlined,
      title: 'Tax you may owe',
      subtitle: 'An estimate from your records',
      value: owed == null
          ? null
          : shownMoney(context, owed, withCurrency: false),
      onTap: () => context.push(AppRoutes.tax),
    );
  }
}

/// How [profit] compares with the period before, or null when there is
/// nothing to compare: a percentage, or, for a loss after a profit, the
/// profit before as money, since a fall past 100% says nothing.
@visibleForTesting
String? profitComparison({
  required int profit,
  required int before,
  required bool hasIncome,
  required String previousLabel,
  required String Function(int minor) plain,
}) {
  if (before <= 0 || !hasIncome) return null;
  if (profit < 0) return '${plain(before)} profit in $previousLabel';
  final change = ((profit - before) * 100 / before).round();
  return switch (change) {
    0 => 'same as $previousLabel',
    > 0 => 'up $change% on $previousLabel',
    _ => 'down ${-change}% on $previousLabel',
  };
}
