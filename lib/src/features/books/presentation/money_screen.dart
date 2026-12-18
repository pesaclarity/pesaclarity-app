import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/accounts/account_info.dart';
import '../../../domain/books/business_report.dart';
import '../../../domain/books/cash_book.dart' show CashBookDay, CashColumn;
import '../../../domain/categories/category_info.dart';
import '../../../domain/enums.dart';
import '../../../domain/ledger/activity_feed.dart';
import '../../../domain/ledger/activity_lines.dart';
import '../../../domain/sales/payment_labels.dart';
import '../../../domain/spaces/business_setup.dart';
import '../../../domain/spaces/money_between_spaces.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/format/ledger_labels.dart';
import '../../../shared/semantic_ids.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/beside_or_under.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../accounts/application/mpesa_lines_providers.dart';
import '../../accounts/application/my_accounts_providers.dart';
import '../../activity/application/activity_providers.dart';
import '../../business_insights/application/business_report_providers.dart';
import '../../currency/application/currency_controller.dart';
import '../../payees/presentation/transaction_sheet.dart';
import '../../sales/application/sales_providers.dart';
import '../../spaces/application/business_setup_providers.dart';
import '../../spaces/application/money_between_spaces_providers.dart';
import '../application/cash_book_providers.dart';

/// Money tab: the business's cash book. What Cash, M-Pesa and Bank hold,
/// then each day's money in and out.
class MoneyScreen extends ConsumerStatefulWidget {
  const MoneyScreen({super.key});

  @override
  ConsumerState<MoneyScreen> createState() => _MoneyScreenState();
}

class _MoneyScreenState extends ConsumerState<MoneyScreen> {
  var _pages = 1;

  @override
  Widget build(BuildContext context) {
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final from = today.addDays(1 - cashBookPageDays * _pages);
    final loaded = ref.watch(cashBookProvider(from));
    final book = loaded.value;
    final accounts = ref.watch(accountInfosProvider).value ?? const {};
    final categories =
        ref.watch(activityCategoryInfosProvider).value ?? const {};
    final hidden = AmountsHidden.of(context);
    // With one M-Pesa line here, its tile says which.
    final hiddenLines = ref.watch(hiddenLineAccountsProvider);
    final wallets = [
      for (final a in accounts.values)
        if (a.type == AccountType.mpesa && !hiddenLines.contains(a.id)) a.id,
    ];
    final line = wallets.length == 1
        ? ref.watch(readLineAccountsProvider)[wallets.single]
        : null;

    String plain(int minor) =>
        moneyOrHidden(minor, hidden: hidden, withCurrency: false);

    Widget pad(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
      child: child,
    );
    final between = ref.watch(moneyBetweenSpacesProvider).value;
    final owners = between != null && between.onOwnersAccounts.isNotEmpty
        ? between
        : null;

    // Ledger (mockup KMoney): the month's profit, the month and today as
    // lines, closing the day, what each column holds, then the book day
    // by day.
    return Scaffold(
      body: TabBody(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            0,
            Layout.tabTop,
            0,
            Layout.tabEnd(context),
          ),
          children: [
            pad(
              TabHeader(
                'Money',
                semanticsId: SemanticIds.titleMoney,
                actions: [
                  IconButton(
                    key: const Key('money-search'),
                    tooltip: 'Search all records',
                    icon: const Icon(Icons.search),
                    onPressed: () => context.go(AppRoutes.activity),
                  ),
                  const AmountsEye(),
                ],
              ),
            ),
            _MonthLines(today: today),
            const _SalesTodayLines(),
            const SizedBox(height: 10),
            const LedgerHair(),
            LedgerRow(
              key: const Key('money-close-day'),
              icon: Icons.check,
              title: 'Close the day',
              subtitle: 'Count your cash',
              onTap: () => context.push(AppRoutes.closeDay),
            ),
            const LedgerHair(),
            if (book == null && loaded.hasError)
              pad(
                ErrorView(
                  'Money in and out could not load.',
                  onRetry: () => ref.invalidate(cashBookProvider(from)),
                ),
              )
            else if (book == null)
              const LoadingView(inList: true)
            else ...[
              if (book.balances.isNotEmpty || owners != null) ...[
                const LedgerSection('Balances'),
                for (final (i, MapEntry(:key, :value))
                    in book.balances.entries.indexed) ...[
                  if (i > 0) const LedgerHair(indent: true),
                  LedgerRow(
                    key: Key('money-balance-${key.name}'),
                    icon: switch (key) {
                      CashColumn.cash => Icons.payments_outlined,
                      CashColumn.mpesa => Icons.phone_android_outlined,
                      CashColumn.bank => Icons.account_balance_outlined,
                    },
                    title: key == CashColumn.mpesa && line != null
                        ? '${key.label} · ${line.label}'
                        : key.label,
                    value: plain(value),
                  ),
                ],
                if (owners != null) ...[
                  if (book.balances.isNotEmpty) const LedgerHair(indent: true),
                  OwnersAccountTile(
                    owners,
                    plain: plain,
                    names: {
                      for (final MapEntry(:key, :value) in accounts.entries)
                        key: value.name,
                    },
                  ),
                ],
              ],
              if (book.days.isEmpty)
                pad(
                  const EmptyNote(
                    'Sales and costs show here once your messages are read, '
                    'or when you add one with +.',
                  ),
                )
              else
                for (final day in book.days)
                  CashBookDayLines(
                    day,
                    today: today,
                    accounts: accounts,
                    categories: categories,
                    plain: plain,
                  ),
              const SizedBox(height: 16),
              Center(
                child: TextButton(
                  onPressed: () => setState(() => _pages++),
                  child: const Text('Show older'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// This month's profit as the lead figure, then the month's sales and
/// costs as lines, each opening its records in Activity.
class _MonthLines extends ConsumerWidget {
  const _MonthLines({required this.today});

  final CalendarDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pnl = ref
        .watch(businessProfitProvider(ReportPeriod.thisMonth(today)))
        .value;
    if (pnl == null) return const SizedBox.shrink();
    final sales = pnl.incomeMinor;
    final profit = pnl.profitMinor;
    final month = ActivityFilter(from: today.yearMonth.firstDay, to: today);
    void open(ActivityType type) => context.go(
      AppRoutes.activityWith(
        ActivityFilter(type: type, from: month.from, to: month.to),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerHero(
          key: const Key('money-profit'),
          label: 'Profit this month',
          minor: profit,
          currency: ref.watch(baseCurrencyProvider),
          caption: profit < 0
              ? 'Costs are more than sales'
              : sales > 0
              ? '${(profit * 100 / sales).round()}% of sales'
              : null,
          belowZero: profit < 0,
        ),
        LedgerSection(monthName(today.yearMonth)),
        LedgerRow(
          key: const Key('money-month-sales'),
          icon: Icons.south_west,
          title: 'Sales',
          value: shownMoney(context, sales),
          onTap: () => open(ActivityType.moneyIn),
        ),
        const LedgerHair(indent: true),
        LedgerRow(
          key: const Key('money-month-costs'),
          icon: Icons.north_east,
          title: 'Costs',
          value: shownMoney(context, pnl.costsMinor),
          onTap: () => open(ActivityType.spending),
        ),
      ],
    );
  }
}

/// A shop's sales today by how people paid, then their total.
class _SalesTodayLines extends ConsumerWidget {
  const _SalesTodayLines();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sells = ref.watch(businessSetupProvider).value?.sells;
    final day = ref.watch(salesTodayProvider).value?.day;
    if (sells == BusinessSells.services || day == null || day.byWay.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      key: const Key('money-sales-today'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LedgerSection('Sales today'),
        for (final MapEntry(:key, :value) in day.byWay.entries)
          _AmountLine(methodLabel(key), shownMoney(context, value)),
        // The total's rule ends at the gutter, as in a sum.
        const Padding(
          padding: EdgeInsetsDirectional.only(
            end: ledgerGutter,
            top: 4,
            bottom: 4,
          ),
          child: LedgerHair(),
        ),
        _AmountLine('Total', shownMoney(context, day.totalMinor), strong: true),
      ],
    );
  }
}

/// A name and its amount on one quiet line; [strong] for a total.
class _AmountLine extends StatelessWidget {
  const _AmountLine(this.name, this.amount, {this.strong = false});

  final String name;
  final String amount;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ledgerGutter,
        vertical: 6,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              style: theme.textTheme.bodyLarge!.copyWith(
                color: strong ? ink : PesaColors.of(context).textMuted,
                fontWeight: strong ? FontWeight.w600 : null,
              ),
            ),
          ),
          const SizedBox(width: 12),
          FigureText(amount, style: AppTypography.rowAmount(ink)),
        ],
      ),
    );
  }
}

/// One day of the cash book in Ledger lines: the day as a section, with
/// its money in and out, then each line.
class CashBookDayLines extends StatelessWidget {
  const CashBookDayLines(
    this.day, {
    required this.today,
    required this.accounts,
    required this.categories,
    required this.plain,
    super.key,
  });

  final CashBookDay day;
  final CalendarDate today;
  final Map<int, AccountInfo> accounts;
  final Map<int, CategoryInfo> categories;
  final String Function(int minor) plain;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      LedgerSection(
        dayHeading(day.date, today: today),
        note: 'In ${plain(day.inMinor)} · Out ${plain(day.outMinor)}',
      ),
      for (final (i, line) in day.lines.indexed) ...[
        if (i > 0) const LedgerHair(),
        CashBookRow(
          line: line,
          accounts: accounts,
          categories: categories,
          plain: plain,
          gutter: ledgerGutter,
        ),
      ],
    ],
  );
}

/// One cash book line: what it was, the account it moved through and when,
/// and the amount in or out.
class CashBookRow extends StatelessWidget {
  const CashBookRow({
    required this.line,
    required this.accounts,
    required this.categories,
    required this.plain,
    this.gutter = 16,
    super.key,
  });

  final ActivityLine line;

  /// Side padding: the Ledger gutter on Money, less inside a group.
  final double gutter;
  final Map<int, AccountInfo> accounts;
  final Map<int, CategoryInfo> categories;
  final String Function(int minor) plain;

  String _account(int id) => switch (accounts[id]) {
    final a? => accountTag(
      a.name,
      a.type,
      heldOn: accounts[a.linkedAccountId]?.name,
    ),
    null => 'Account',
  };

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    return switch (line) {
      EntryLine(:final entry) => _row(
        context,
        title: cashBookTitle(
          entry,
          categoryName: categories[entry.categoryId]?.name,
        ),
        account: _account(entry.accountId),
        when: formatTime(entry.occurredAt),
        amount: _signed(
          context,
          entry.signedMinor,
          borrowed: entry.kind == TransactionKind.fulizaDraw,
        ),
        onTap: () => showTransactionSheet(context, entry.id),
      ),
      OwnTransferLine(:final outflow, :final inflow, :final shown) => _row(
        context,
        title: outflow != null
            ? 'Moved to ${inflow == null ? 'another account' : _account(inflow.accountId)}'
            : 'Moved from another account',
        account: _account(shown.accountId),
        when: formatTime(shown.occurredAt),
        amount: Text(
          plain(shown.amountMinor),
          style: AppTypography.rowAmount(colors.textMuted),
        ),
      ),
      DailyNoiseLine() && final noise => _row(
        context,
        title: noiseTitle(noise.group),
        account: _account(noise.accountId),
        when: noise.count == 1 ? '1 entry' : '${noise.count} entries',
        amount: _signed(
          context,
          noise.direction == TransactionDirection.inflow
              ? noise.totalMinor
              : -noise.totalMinor,
          // Fuliza is borrowed money: it comes in, but it is not income.
          borrowed: noise.group == NoiseGroup.fulizaDraws,
        ),
      ),
    };
  }

  Widget _row(
    BuildContext context, {
    required String title,
    required String account,
    required String when,
    required Widget amount,
    VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(gutter, 12, gutter, 12),
        // The amount moves under the name at larger text, where the name
        // would otherwise break a word.
        child: BesideOrUnder(
          gap: 12,
          leadMinWidth: RowName.widestWord(
            context,
            title,
            theme.textTheme.titleMedium,
          ),
          lead: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              RowName(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Row(
                children: [
                  Flexible(child: Tag(account)),
                  const SizedBox(width: 8),
                  Text(
                    when,
                    style: theme.textTheme.bodyMedium!.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
            ],
          ),
          end: amount,
        ),
      ),
    );
  }

  Widget _signed(
    BuildContext context,
    int signedMinor, {
    bool borrowed = false,
  }) {
    final colors = PesaColors.of(context);
    final inflow = signedMinor > 0;
    return Text(
      inflow ? '+${plain(signedMinor)}' : '-${plain(-signedMinor)}',
      style: AppTypography.rowAmount(
        inflow && !borrowed
            ? colors.successText
            : Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}

/// The business's money on the owner's accounts (decision 0027): "On your
/// M-Pesa 650" ("On your own accounts" when there is more than one), or
/// below zero "You have put in 350", which is not money the business has.
class OwnersAccountTile extends StatelessWidget {
  const OwnersAccountTile(
    this.between, {
    required this.plain,
    required this.names,
    super.key,
  });

  final MoneyBetweenSpaces between;
  final String Function(int minor) plain;

  /// Account names by id.
  final Map<int, String> names;

  @override
  Widget build(BuildContext context) {
    final owners = between.onOwnersAccounts;
    final total = owners.values.fold(0, (sum, v) => sum + v);
    if (total < 0) {
      return LedgerRow(
        key: const Key('money-owners-account'),
        icon: Icons.person_outline,
        title: 'You have put in',
        subtitle: 'Not counted as money the business has',
        value: plain(-total),
      );
    }
    final label = owners.length == 1
        ? ownersAccountLabel(names[owners.keys.single.id])
        : 'On your own accounts';
    return LedgerRow(
      key: const Key('money-owners-account'),
      icon: Icons.person_outline,
      title: label,
      value: plain(total),
    );
  }
}

/// "On your M-Pesa" for the owner's account named "Your M-Pesa".
String ownersAccountLabel(String? name) {
  if (name == null) return 'On your own account';
  if (name.startsWith('Your ')) return 'On your ${name.substring(5)}';
  return 'On $name';
}
