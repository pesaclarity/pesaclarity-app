import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/perf/startup_timeline.dart';
import '../../../core/time/clock.dart';
import '../../../domain/documents/invoice.dart';
import '../../../domain/enums.dart';
import '../../../domain/hours/hours.dart';
import '../../../domain/income/income_sources.dart';
import '../../../domain/ledger/activity_feed.dart';
import '../../../domain/people/people.dart';
import '../../../domain/spaces/business_setup.dart';
import '../../../domain/spaces/space.dart';
import '../../../domain/spaces/space_summary.dart';
import '../../../domain/stock/stock.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/hero_figure_card.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/sections.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../app_status/presentation/app_notice_cards.dart';
import '../../ask/presentation/ask_entry.dart';
import '../../consulting/presentation/consulting_home_screen.dart';
import '../../contracts/application/engagement_providers.dart';
import '../../hours/application/hours_providers.dart';
import '../../hours/presentation/log_hours_sheet.dart';
import '../../income/application/income_providers.dart';
import '../../invoices/application/invoice_providers.dart';
import '../../people/application/people_providers.dart';
import '../../review/presentation/review_spike_card.dart';
import '../../sales/application/sales_providers.dart';
import '../../sales/presentation/pay_sheet.dart';
import '../../sales/presentation/records_sheets.dart';
import '../../sales/presentation/waiting_payments_card.dart';
import '../../sharing/presentation/group_sync_widgets.dart';
import '../../spaces/application/business_setup_providers.dart';
import '../../spaces/application/spaces_providers.dart';
import '../../spaces/presentation/business_setup_card.dart';
import '../../spaces/presentation/restore_check_card.dart';
import '../../spaces/presentation/shared_line_card.dart';
import '../../stock/application/stock_providers.dart';
import '../application/cash_flow_forecast_provider.dart';
import '../application/health_index_provider.dart';
import '../application/safe_to_spend_provider.dart';
import '../application/upcoming_bills_provider.dart';
import 'add_menu.dart';
import 'cash_below_zero_card.dart';
import 'home_cards.dart';
import 'ledger_header.dart';
import 'not_yet_sorted_card.dart';
import 'personal_home.dart';

/// A red card's figure: the one place the currency code shows.
String _kes(BuildContext context, int minor) =>
    shownMoney(context, minor, withCurrency: true);

/// Every other amount: a plain number in the base currency.
String _plain(BuildContext context, int minor) => shownMoney(context, minor);

/// The startup phase Home marks once its cards show their numbers.
const homeShownPhase = 'home data shown';

/// Marks startup's [homeShownPhase] once Home's main cards have loaded,
/// after the frame that shows them (see [StartupTimeline]).
void _markShown(WidgetRef ref) {
  if (!StartupTimeline.waitsFor(homeShownPhase)) return;
  final loading = [
    ref.watch(safeToSpendTodayProvider),
    ref.watch(healthIndexProvider),
    ref.watch(cashFlowForecastProvider),
    ref.watch(upcomingBillsProvider),
  ].any((value) => value.isLoading);
  if (loading) return;
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => StartupTimeline.mark(homeShownPhase),
  );
}

/// Home tab: how am I doing today?
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final sources =
        ref.watch(incomeSourcesProvider).value ?? const IncomeSources({});
    final bills = ref.watch(upcomingBillsProvider).value ?? const [];

    _markShown(ref);
    final space = ref.watch(activeSpaceProvider);
    final isBusiness = space.kind == SpaceKind.business;
    // Products and both lead with today's sales; services with profit.
    final sells = ref.watch(businessSetupProvider).value?.sells;
    final sellsProducts = isBusiness && sells != BusinessSells.services;
    // A consulting space's Home is Consulting Home (mockup 02 A).
    if (isBusiness && sells == BusinessSells.services) {
      return const ConsultingHomeScreen(asTab: true);
    }

    void openActivity(ActivityFilter filter) =>
        context.go(AppRoutes.activityWith(filter));

    final thisMonth = ActivityFilter(from: today.yearMonth.firstDay, to: today);
    return Scaffold(
      body: TabBody(
        child: AmountsHiddenScope(
          child: AskBarScope(
            builder: (context, bottomPadding) => GroupSyncRefresh(
              child: ListView(
                padding: EdgeInsets.fromLTRB(0, 0, 0, bottomPadding),
                children: [
                  // In the app the bar stays above the list instead.
                  Builder(
                    builder: (context) => TabBody.keepsBar(context)
                        ? const SizedBox.shrink()
                        : const LedgerTopBar(),
                  ),
                  const LedgerGreeting(),
                  // A shop's Today (Ledger): sales today, the four
                  // records, what waits for payment and this month.
                  if (sellsProducts)
                    _ShopToday(
                      summary: ref.watch(spaceSummaryProvider).value,
                      today: today,
                      onSummary: () => openActivity(thisMonth),
                      weekByWeek: sources.irregular,
                    )
                  else if (space.kind != SpaceKind.personal)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _SpaceSummaryCard(
                            ref.watch(spaceSummaryProvider).value,
                            failed: ref.watch(spaceSummaryProvider).hasError,
                            kind: space.kind,
                            onTap: () => openActivity(thisMonth),
                          ),
                          const SizedBox(height: 12),
                          const AppNoticeCards(),
                          const RestoreCheckCard(),
                          if (isBusiness) ...[
                            const _QuickButtons(),
                            const SizedBox(height: 12),
                            const _HoursCards(),
                            const WaitingPaymentsCard(),
                          ],
                          if (space.kind == SpaceKind.business)
                            const BusinessSetupCard(),
                          const SharedLineCard(),
                          const CashBelowZeroCard(),
                          const ReviewSpikeCard(),
                          const NotYetSortedCard(),
                          const WhatWasThisCard(),
                          if (sources.irregular) const WeekByWeekCard(),
                        ],
                      ),
                    ),
                  if (space.kind != SpaceKind.personal)
                    HomeComingUp(bills: bills, today: today)
                  else
                    PersonalHome(today: today),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A services business's quick records on Today, two by two: Got paid,
/// Spent, Log hours, Billed. Below them, its cash book and More ways to
/// record: cash in or out, pay yourself and statements. A shop has the
/// round actions of [_Acts] instead.
class _QuickButtons extends StatelessWidget {
  const _QuickButtons();

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final buttons = [
      _QuickButton(
        'Got paid',
        'A client pays what they owe',
        () => showGotPaidSheet(context),
      ),
      _QuickButton(
        'Spent',
        'A business cost',
        () => showBoughtSheet(context, costOnly: true),
      ),
      _QuickButton(
        'Log hours',
        'Time on a project',
        () => showLogHoursSheet(context),
      ),
      _QuickButton(
        'Billed',
        'Make an invoice',
        () => context.push(AppRoutes.newInvoice()),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < buttons.length; i += 2) ...[
          if (i > 0) const SizedBox(height: Layout.cardGap),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: buttons[i]),
                const SizedBox(width: Layout.cardGap),
                Expanded(child: buttons[i + 1]),
              ],
            ),
          ),
        ],
        for (final (key, title, subtitle, onTap) in [
          (
            'quick-money',
            'Money',
            'Your cash book: money in and out',
            () => context.push(AppRoutes.servicesMoney),
          ),
          (
            'quick-more',
            'More ways to record',
            'Cash in or out, pay yourself, a statement',
            () => showAddMenu(context, business: true),
          ),
        ]) ...[
          const SizedBox(height: Layout.cardGap),
          Card(
            child: ListTile(
              key: Key(key),
              title: Text(title),
              subtitle: Text(subtitle),
              trailing: Icon(Icons.chevron_right, color: colors.textMuted),
              onTap: onTap,
            ),
          ),
        ],
      ],
    );
  }
}

class _QuickButton extends StatelessWidget {
  const _QuickButton(this.title, this.subtitle, this.onTap);

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return Card(
      key: Key('quick-${title.toLowerCase().replaceAll(' ', '-')}'),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Layout.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall!.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A shop's Today (Ledger, mockup KToday), top to bottom: sales today,
/// the round actions, what waits for payment, this month as lines, then
/// whatever needs the owner, each on its own.
class _ShopToday extends StatelessWidget {
  const _ShopToday({
    required this.summary,
    required this.today,
    required this.onSummary,
    required this.weekByWeek,
  });

  final SpaceSummary? summary;
  final CalendarDate today;
  final VoidCallback onSummary;
  final bool weekByWeek;

  @override
  Widget build(BuildContext context) {
    Widget pad(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
      child: child,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        pad(const _SalesTodayCard()),
        pad(const RestoreCheckCard()),
        const _Acts(),
        const WaitingPaymentsCard(),
        _ShopMonth(summary, today: today, onTap: onSummary),
        const SizedBox(height: 12),
        pad(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppNoticeCards(),
              const BusinessSetupCard(),
              const SharedLineCard(),
              const CashBelowZeroCard(),
              const ReviewSpikeCard(),
              const NotYetSortedCard(),
              const WhatWasThisCard(),
              if (weekByWeek) const WeekByWeekCard(),
            ],
          ),
        ),
      ],
    );
  }
}

/// Today in a business that sells products: sales so far, how they
/// compare with a usual day like it, and how people paid, as a bar and a
/// line under it.
class _SalesTodayCard extends ConsumerWidget {
  const _SalesTodayCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sales = ref.watch(salesTodayProvider).value;
    final day = sales?.day;
    // Nothing sold yet today: say what will show instead of a nought.
    if (day == null || day.byWay.isEmpty) {
      // No amount yet, so no eye to hide one.
      return const HeroFigureCard(
        key: Key('sales-today'),
        label: 'Sales today',
        caption: 'Sales show here as you sell.',
        showEye: false,
      );
    }
    final usual = sales!.usualMinor;
    final weekday = weekdayName(day.date);
    final compared = usual == null || day.totalMinor == 0
        ? null
        : _compared(context, day.totalMinor, usual, weekday);
    return HeroFigureCard(
      key: const Key('sales-today'),
      label: 'Sales today',
      figure: _kes(context, day.totalMinor),
      caption: compared,
      // The eye is in the top bar (Ledger).
      showEye: false,
      footer: _SalesWays(day.byWay),
    );
  }
}

/// How today's sales were paid: a thin bar split by way, then each way
/// and its amount in a line.
class _SalesWays extends StatelessWidget {
  const _SalesWays(this.byWay);

  final Map<SalePaymentMethod, int> byWay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    Color tone(SalePaymentMethod way) => switch (way) {
      SalePaymentMethod.cash => theme.colorScheme.onSurface,
      SalePaymentMethod.mpesa => colors.success,
      SalePaymentMethod.bank => colors.markBlue,
      SalePaymentMethod.credit => colors.warning,
    };
    final total = byWay.values.fold(0, (sum, v) => sum + v.abs());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The line under it says the same in words.
        ExcludeSemantics(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 6,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, MapEntry(:key, :value))
                      in byWay.entries.indexed) ...[
                    if (i > 0) const SizedBox(width: 2),
                    Expanded(
                      flex: total == 0
                          ? 1
                          : (value.abs() * 1000 / total).round().clamp(1, 1000),
                      child: ColoredBox(color: tone(key)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          [
            for (final MapEntry(:key, :value) in byWay.entries)
              '${methodLabel(key)} ${_plain(context, value)}',
          ].join(' · '),
          key: const Key('sales-today-ways'),
          style: theme.textTheme.bodyMedium!.copyWith(color: colors.textMuted),
        ),
      ],
    );
  }
}

/// A shop's round actions on Today (Ledger): Bought, Got paid, Paid and
/// Close day, then More for the other ways to record.
class _Acts extends StatelessWidget {
  const _Acts();

  @override
  Widget build(BuildContext context) {
    final acts = [
      (
        'quick-bought',
        'Bought',
        Icons.shopping_cart_outlined,
        () => showBoughtSheet(context),
      ),
      (
        'quick-got-paid',
        'Got paid',
        Icons.south_west,
        () => showGotPaidSheet(context),
      ),
      ('quick-paid', 'Paid', Icons.north_east, () => showPaidSheet(context)),
      (
        'quick-close-the-day',
        'Close day',
        Icons.check,
        () => context.push(AppRoutes.closeDay),
      ),
    ];
    final items = [
      for (final (key, label, icon, onTap) in acts)
        _Act(key: Key(key), label: label, icon: icon, onTap: onTap),
      _Act(
        key: const Key('quick-more'),
        label: 'More',
        semanticsLabel: 'More ways to record',
        icon: Icons.more_horiz,
        muted: true,
        onTap: () => showAddMenu(context, business: true),
      ),
    ];
    // Five across while every word of the names fits whole; at large text
    // fewer, on more rows.
    final wordStyle = _Act.labelStyle(context);
    final scaler = MediaQuery.textScalerOf(context);
    var widest = 52.0;
    for (final (_, label, _, _) in acts) {
      for (final word in label.split(' ')) {
        final painter = TextPainter(
          text: TextSpan(text: word, style: wordStyle),
          textDirection: TextDirection.ltr,
          textScaler: scaler,
        )..layout();
        if (painter.width > widest) widest = painter.width;
        painter.dispose();
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final perRow = (constraints.maxWidth / (widest + 12)).floor().clamp(
            2,
            items.length,
          );
          return Column(
            children: [
              for (var i = 0; i < items.length; i += perRow)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var j = i; j < i + perRow; j++)
                      Expanded(
                        child: j < items.length
                            ? items[j]
                            : const SizedBox.shrink(),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}

/// One round action: an icon in a ring, its name under it.
class _Act extends StatelessWidget {
  const _Act({
    required this.label,
    required this.icon,
    required this.onTap,
    this.semanticsLabel,
    this.muted = false,
    super.key,
  });

  final String label;
  final String? semanticsLabel;
  final IconData icon;
  final VoidCallback onTap;

  /// More: a filled circle in the muted colour, not a ring.
  final bool muted;

  /// The name's style, before its colour.
  static TextStyle labelStyle(BuildContext context) =>
      Theme.of(context).textTheme.labelMedium!
          .copyWith(fontSize: 12, fontWeight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final ink = muted ? colors.textMuted : theme.colorScheme.onSurface;
    return Semantics(
      button: true,
      label: semanticsLabel ?? label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 76),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: muted ? colors.selected : null,
                    border: muted ? null : Border.all(color: colors.border),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 21, color: ink),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: labelStyle(context).copyWith(color: ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// This month on a shop's Today, as lines: sales with costs and profit
/// under them, what makes them up and what was paid to the owner, the
/// stock running low and what customers owe. Each opens its detail.
class _ShopMonth extends ConsumerWidget {
  const _ShopMonth(this.summary, {required this.today, required this.onTap});

  final SpaceSummary? summary;
  final CalendarDate today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PesaColors.of(context);
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final summary = this.summary;
    final low = [
      for (final i in ref.watch(itemsProvider).value ?? const <Item>[])
        if (i.isLow) i,
    ]..sort((a, b) => a.stockMilli.compareTo(b.stockMilli));
    final owing = [
      for (final c
          in ref.watch(customersProvider).value ?? const <CustomerAccount>[])
        if (c.owedMinor > 0) c,
    ];
    final owed = owing.fold(0, (sum, c) => sum + c.owedMinor);
    // Each line, and whether it has an icon (its hairline starts past it).
    final lines = <(Widget, bool)>[
      if (summary != null) ...[
        (
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LedgerRow(
                key: const Key('space-summary'),
                icon: Icons.account_balance_wallet_outlined,
                title: monthName(today.yearMonth),
                subtitle:
                    'Costs ${_plain(context, summary.outMinor)} · '
                    '${summary.figureMinor < 0 ? 'loss' : 'profit'} '
                    '${_plain(context, summary.figureMinor.abs())}',
                value: _plain(context, summary.inMinor),
                onTap: onTap,
              ),
              // What makes it up, quieter, under the month's name.
              for (final row in summary.rows)
                _BreakdownLine(
                  row.name,
                  _plain(context, row.amountMinor),
                  color: row.isIncome ? colors.successText : onSurface,
                ),
              if (summary.rows.isNotEmpty) const SizedBox(height: 8),
            ],
          ),
          true,
        ),
        if (summary.paidYourselfMinor > 0)
          (
            LedgerRow(
              key: const Key('space-paid-yourself'),
              icon: Icons.person_outline,
              title: 'Paid yourself',
              subtitle:
                  'Moved to Personal. It counts as income there, not as a '
                  'cost here.',
              value: _plain(context, summary.paidYourselfMinor),
            ),
            true,
          ),
      ],
      if (low.isNotEmpty)
        (
          LedgerRow(
            key: const Key('today-stock-low'),
            icon: Icons.inventory_2_outlined,
            tone: colors.warning,
            title: 'Stock to watch',
            subtitle:
                '${low.length} running low · ${low.first.name} '
                '${stockText(low.first)}${low.first.unit == null ? '' : ' left'}',
            onTap: () => context.go(AppRoutes.stock),
          ),
          true,
        ),
      if (owing.isNotEmpty)
        (
          LedgerRow(
            key: const Key('today-customers-owe'),
            icon: Icons.people_outline,
            title: 'Owed to you',
            subtitle: owing.length == 1
                ? '1 customer'
                : '${owing.length} customers',
            value: _plain(context, owed),
            onTap: () => context.go(AppRoutes.people),
          ),
          true,
        ),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LedgerSection('This month'),
        for (final (i, (line, _)) in lines.indexed) ...[
          if (i > 0) LedgerHair(indent: lines[i - 1].$2 && lines[i].$2),
          line,
        ],
        const LedgerHair(),
      ],
    );
  }
}

/// Today against a usual day: up by a share, about the same, or what a
/// usual day sells.
String _compared(BuildContext context, int today, int usual, String weekday) {
  final percent = ((today - usual) * 100 / usual).round();
  if (percent == 0) return 'About the same as a usual $weekday';
  if (percent > 0) return 'Up $percent% on a usual $weekday';
  return 'A usual $weekday is ${_plain(context, usual)}';
}

/// What a space's Home says when its summary could not be read.
const spaceSummaryNotRead = "Couldn't read this space. Nothing was changed.";

/// The line under a space's balance naming the accounts it leaves out for
/// want of an exchange rate.
String spaceBalanceWithout(List<String> names) =>
    'Without ${names.length == 1 ? names.single : '${names.length} accounts'}'
    ': no exchange rate';

/// The top of Home for a space that is not Personal: profit for a business,
/// rental or farm, what is left for a household, a savings group's pot.
class _SpaceSummaryCard extends StatelessWidget {
  const _SpaceSummaryCard(
    this.summary, {
    required this.kind,
    required this.onTap,
    this.failed = false,
  });

  final SpaceSummary? summary;
  final SpaceKind kind;
  final VoidCallback onTap;

  /// Whether the summary could not be read: said so, never shown as a
  /// space with no transactions (HX-32).
  final bool failed;

  @override
  Widget build(BuildContext context) {
    final summary = this.summary;
    if (failed && summary == null) {
      return HeroFigureCard(
        key: const Key('space-summary-failed'),
        label: kind.label,
        caption: spaceSummaryNotRead,
        showEye: false,
      );
    }
    if (summary == null) {
      return HeroFigureCard(
        label: kind.label,
        caption: 'Shows once this space has transactions.',
        showEye: true,
      );
    }
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final colors = PesaColors.of(context);
    final inLabel = switch (kind) {
      SpaceKind.business || SpaceKind.farm => 'Sales',
      SpaceKind.rentalProperty => 'Rent',
      _ => 'In',
    };
    final detail = switch (kind) {
      SpaceKind.business || SpaceKind.rentalProperty || SpaceKind.farm =>
        '$inLabel ${_plain(context, summary.inMinor)} · costs '
            '${_plain(context, summary.outMinor)}',
      SpaceKind.household =>
        'In ${_plain(context, summary.inMinor)} · out '
            '${_plain(context, summary.outMinor)}'
            '${summary.payersCount > 1 ? ' · ${summary.payersCount} people '
                      'add money' : ''}',
      SpaceKind.savingsGroup => [
        summary.payersCount == 1
            ? '1 member paid in this month'
            : '${summary.payersCount} members paid in this month',
        if (summary.loansOutCount > 0)
          summary.loansOutCount == 1
              ? '1 loan out'
              : '${summary.loansOutCount} loans out',
      ].join(' · '),
      SpaceKind.personal || SpaceKind.other =>
        'In ${_plain(context, summary.inMinor)} · out '
            '${_plain(context, summary.outMinor)} this month',
    };
    final since = kind == SpaceKind.farm
        ? 'Since ${shortDate(summary.from)}'
        : null;
    // The balance leaves out accounts with no rate: a part, said as one.
    final without = summary.showsBalance && summary.balanceWithout.isNotEmpty
        ? spaceBalanceWithout(summary.balanceWithout)
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroFigureCard(
          key: const Key('space-summary'),
          label: summary.headline,
          figure: _kes(context, summary.figureMinor),
          caption: [detail, ?since, ?without].join('\n'),
          showEye: true,
          onTap: onTap,
        ),
        if (kind.makesProfit && summary.rows.isNotEmpty) ...[
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                for (final (i, row) in summary.rows.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  ListTile(
                    title: Text(row.name),
                    trailing: Text(
                      _plain(context, row.amountMinor),
                      style: AppTypography.rowAmount(
                        row.isIncome ? colors.successText : onSurface,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (kind.makesProfit && summary.paidYourselfMinor > 0) ...[
          const SizedBox(height: 12),
          Card(
            key: const Key('space-paid-yourself'),
            child: ListTile(
              title: const Text('Paid yourself'),
              subtitle: const Text(
                'Moved to Personal. It counts as income there, not as a '
                'cost here.',
              ),
              trailing: Text(
                _plain(context, summary.paidYourselfMinor),
                style: AppTypography.rowAmount(onSurface),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// A services business's hours: this week by client and what it bills,
/// and the hours not billed yet.
class _HoursCards extends ConsumerWidget {
  const _HoursCards();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final week = ref.watch(weekHoursProvider(weekStart(today))).value;
    final unbilled = ref.watch(unbilledHoursProvider).value ?? const [];
    final others = ref.watch(otherToBillProvider).value ?? const [];
    final owed = ref.watch(owedTotalsProvider);
    final open = [
      for (final v
          in ref.watch(invoicesProvider).value ?? const <InvoiceView>[])
        if (v.status != InvoiceStatus.paid) v,
    ];
    final owes = owed != null && owed.waitingMinor > 0;
    if (week == null ||
        (week.entries.isEmpty && unbilled.isEmpty && others.isEmpty && !owes)) {
      return const SizedBox.shrink();
    }
    final late = open.where((v) => v.status == InvoiceStatus.overdue).length;
    final unbilledMinutes = unbilled.fold(0, (sum, e) => sum + e.minutes);
    final currencies = {for (final o in others) o.amount.currency};
    final othersText = currencies.length == 1
        ? formatMoney(
            Money(
              others.fold(0, (sum, o) => sum + o.amount.minorUnits),
              currency: currencies.single,
            ),
          )
        : '${others.length}';
    final muted = theme.textTheme.bodySmall!.copyWith(color: colors.textMuted);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Column(
          children: [
            ListTile(
              key: const Key('today-hours-week'),
              title: const Text('Hours this week'),
              subtitle: Text(
                [
                  '${hoursText(week.loggedMinutes)} h',
                  for (final MapEntry(:key, :value) in week.byClient.entries)
                    '${clientShort(key)} ${hoursText(value)}',
                ].join(' · '),
                style: muted,
              ),
              trailing: _AmountThen(_plain(context, week.amountMinor)),
              onTap: () => context.push(AppRoutes.hoursWeek),
            ),
            if (unbilledMinutes > 0 || others.isNotEmpty) ...[
              const Divider(height: 1),
              ListTile(
                key: const Key('today-hours-unbilled'),
                title: const Text('To bill'),
                subtitle: Text(
                  [
                    if (unbilledMinutes > 0) 'Since your last invoices',
                    for (final o in others)
                      '${o.label} ${formatMoney(o.amount, withCurrency: false)}',
                  ].join(' · '),
                  style: muted,
                ),
                trailing: _AmountThen(
                  unbilledMinutes > 0
                      ? '${hoursText(unbilledMinutes)} h'
                      : othersText,
                ),
                onTap: () => context.push(
                  unbilledMinutes > 0 ? AppRoutes.hoursWeek : AppRoutes.stock,
                ),
              ),
            ],
            if (owes) ...[
              const Divider(height: 1),
              ListTile(
                key: const Key('today-owed'),
                title: const Text('Owed to you'),
                subtitle: Text(
                  [
                    if (late > 0) '$late overdue',
                    if (open.length > late) '${open.length - late} not yet due',
                  ].join(' · '),
                  style: muted,
                ),
                trailing: _AmountThen(
                  '${owed.approx ? '≈ ' : ''}'
                  '${_plain(context, owed.waitingMinor)}',
                ),
                onTap: () => context.push(AppRoutes.invoices),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A line of what makes up the month, past the month's icon: the name
/// muted and the amount at the end.
class _BreakdownLine extends StatelessWidget {
  const _BreakdownLine(this.name, this.amount, {required this.color});

  final String name;
  final String amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(70, 2, 44, 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              style: theme.textTheme.bodyMedium!.copyWith(
                color: PesaColors.of(context).textMuted,
              ),
            ),
          ),
          const SizedBox(width: 12),
          FigureText(
            amount,
            style: AppTypography.rowAmount(color)
                .copyWith(fontSize: theme.textTheme.bodyMedium!.fontSize),
          ),
        ],
      ),
    );
  }
}

/// A tappable row's figure at its end, then ›: the row's one action.
class _AmountThen extends StatelessWidget {
  const _AmountThen(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        text,
        style: AppTypography.rowAmount(Theme.of(context).colorScheme.onSurface),
      ),
      const SizedBox(width: 4),
      Icon(Icons.chevron_right, color: PesaColors.of(context).textMuted),
    ],
  );
}
