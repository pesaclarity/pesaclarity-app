import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/enums.dart';
import '../../../domain/ledger/balance_check.dart';
import '../../../domain/ledger/fuliza.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../../domain/time/work_calendar.dart' show clockTime;
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/hero_figure_card.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../balances/application/balances_providers.dart';
import '../../balances/presentation/add_missing_sheet.dart';
import '../../balances/presentation/balance_text.dart';
import '../../balances/presentation/ledger_controls.dart';

/// The words on the Fuliza screen.
abstract final class FulizaText {
  static const title = 'Fuliza';
  static const owed = 'Owed';
  static const repayment = 'Repayment';
  static const draw = 'Draw';
  static const earlier = 'Earlier';
  static const keptFromMoneyIn = 'kept from money in';
  static String drawOn(String day) => 'Draw, $day';
  static String drawsOn(String days) => 'Draws, $days';
  static const accessFees = 'Access fees';
  static const dailyCharges = 'Daily charges';
  static const beforeRecords = 'Owed before your records';
  static const notExplained = 'Not explained';
  static String fee(String amount) => 'fee $amount';
  static String total(String amount) => 'total $amount';
  static const nothingYet = 'No Fuliza on this line yet.';
}

/// Opens the Fuliza of the M-Pesa line [accountId].
Future<void> showFulizaScreen(BuildContext context, int accountId) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FulizaScreen(accountId: accountId),
      ),
    );

/// One M-Pesa line's Fuliza (Phase 3, screen Fuliza): what is owed now,
/// each repayment split by what the records show it paid off (owner
/// decision D-23), the draws with their fees, and a difference no entry
/// explains as the balance check's own card. Nothing here is worked out
/// apart from the ledger: the split is [FulizaLedger.splitOf].
class FulizaScreen extends ConsumerWidget {
  const FulizaScreen({required this.accountId, super.key});

  final int accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(balancesOverviewProvider);
    final overview = state.value;
    final balance = overview?.accounts
        .where((a) => a.account.id == accountId)
        .firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: const Text(FulizaText.title),
        actions: const [AmountsEye(), SizedBox(width: 8)],
      ),
      body: AmountsHiddenScope(
        child: overview == null
            ? state.hasError
                  ? ErrorView(
                      'Fuliza could not load.',
                      onRetry: () => ref.invalidate(balancesOverviewProvider),
                    )
                  : const LoadingView()
            : balance == null
            ? const EmptyNote(FulizaText.nothingYet)
            : _Body(
                balance: balance,
                all: [...overview.entries, ...overview.records],
                today: CalendarDate.local(overview.now),
              ),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.balance, required this.all, required this.today});

  final AccountBalance balance;
  final List<LedgerEntry> all;
  final CalendarDate today;

  @override
  Widget build(BuildContext context) {
    final id = balance.account.id;
    final ledger = FulizaLedger.of(all);
    // Draws, repayment messages, and money in M-Pesa kept for Fuliza with
    // no message of its own: newest first.
    final rows = [
      for (final e in all)
        if (e.accountId == id &&
            (e.kind == TransactionKind.fulizaDraw || ledger.splitOf(e) != null))
          e,
    ]..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    final latest = rows.firstOrNull?.date;
    final recent = [
      for (final e in rows)
        if (e.date == latest) e,
    ];
    final earlier = [
      for (final e in rows)
        if (e.date != latest) e,
    ];
    final gap = balance.check.gaps.lastOrNull;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        Layout.gutter,
        8,
        Layout.gutter,
        Layout.listEnd(context),
      ),
      children: [
        HeroFigureCard(
          label: '${FulizaText.owed} · ${balance.account.name}',
          figure: shownMoney(
            context,
            balance.fulizaOwedMinor,
            withCurrency: true,
          ),
        ),
        if (rows.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: Layout.cardGap),
            child: Text(FulizaText.nothingYet),
          ),
        if (recent.isNotEmpty) ...[
          SectionLabel(dayLabel(latest!, thisYear: today.year)),
          Card(
            child: Column(
              children: [
                for (final e in recent)
                  _FulizaRow(entry: e, ledger: ledger, today: today),
              ],
            ),
          ),
        ],
        if (earlier.isNotEmpty) ...[
          const SectionLabel(FulizaText.earlier),
          Card(
            child: Column(
              children: [
                for (final e in earlier)
                  _FulizaRow(
                    entry: e,
                    ledger: ledger,
                    today: today,
                    withDay: true,
                  ),
              ],
            ),
          ),
        ],
        if (gap != null) _GapCard(gap: gap, balance: balance),
      ],
    );
  }
}

/// A draw or a repayment, a letter tile and its amount; a repayment with
/// what it paid off under it.
class _FulizaRow extends StatelessWidget {
  const _FulizaRow({
    required this.entry,
    required this.ledger,
    required this.today,
    this.withDay = false,
  });

  final LedgerEntry entry;
  final FulizaLedger ledger;
  final CalendarDate today;
  final bool withDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    String money(int minor) => shownMoney(context, minor, withCurrency: false);
    String day(CalendarDate d) => dayLabel(d, thisYear: today.year);
    final e = entry;
    final when = withDay ? day(e.date) : clockTime(e.occurredAt);
    final isDraw = e.kind == TransactionKind.fulizaDraw;
    final split = isDraw ? null : ledger.splitOf(e);
    final caption = isDraw
        ? [
            when,
            if (e.feeMinor > 0) FulizaText.fee(money(e.feeMinor)),
            if (e.owedAfterMinor case final total? when total > 0)
              FulizaText.total(money(total)),
          ].join(' · ')
        : [
            when,
            if (e.kind != TransactionKind.fulizaRepayment)
              FulizaText.keptFromMoneyIn,
          ].join(' · ');
    final repaid = split?.totalMinor ?? e.amountMinor;
    final parts = <(String, int, bool)>[];
    if (split != null) {
      final draws = split.draws;
      if (draws.isNotEmpty) {
        final last = draws.last;
        final rest = draws.sublist(0, draws.length - 1);
        if (rest.isNotEmpty) {
          final days = {for (final d in rest) day(d.$1.date)}.toList();
          final named = days.length <= 2
              ? days.join(' and ')
              : '${days.first} to ${days.last}';
          parts.add((
            FulizaText.drawsOn(named),
            rest.fold(0, (s, d) => s + d.$2),
            false,
          ));
        }
        parts.add((FulizaText.drawOn(day(last.$1.date)), last.$2, false));
        // This draw first, as the person reads it (D-23).
        if (parts.length == 2) parts.insert(0, parts.removeAt(1));
      }
      if (split.accessFeesMinor > 0) {
        parts.add((FulizaText.accessFees, split.accessFeesMinor, false));
      }
      if (split.dailyChargesMinor > 0) {
        parts.add((FulizaText.dailyCharges, split.dailyChargesMinor, false));
      }
      if (split.beforeRecordsMinor > 0) {
        parts.add((FulizaText.beforeRecords, split.beforeRecordsMinor, false));
      }
      if (split.unexplainedMinor > 0) {
        parts.add((FulizaText.notExplained, split.unexplainedMinor, true));
      }
    }
    return Semantics(
      container: true,
      child: Padding(
        key: Key('fuliza-row-${e.id}'),
        padding: const EdgeInsets.all(Layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const InitialsBadge('F'),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isDraw ? FulizaText.draw : FulizaText.repayment,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        caption,
                        style: theme.textTheme.bodySmall!.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  isDraw ? money(e.amountMinor) : '−${money(repaid)}',
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            for (final (label, minor, attention) in parts)
              Padding(
                padding: const EdgeInsets.only(left: 56, top: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: theme.textTheme.bodyMedium!.copyWith(
                          color: attention
                              ? theme.colorScheme.error
                              : colors.textMuted,
                        ),
                      ),
                    ),
                    Text(money(minor), style: theme.textTheme.bodyMedium),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The balance check's card for the line's latest difference, with its
/// own choices: Add it, and Still waiting or Ignore.
class _GapCard extends StatelessWidget {
  const _GapCard({required this.gap, required this.balance});

  final BalanceGap gap;
  final AccountBalance balance;

  @override
  Widget build(BuildContext context) {
    final amount = shownMoney(context, gap.gapMinor.abs(), withCurrency: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionLabel(BalanceText.notInBook),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Layout.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  BalanceText.notInBookDetail(
                    balance.account.name,
                    '${gap.gapMinor >= 0 ? '+' : '−'}$amount',
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  key: const Key('fuliza-gap-add'),
                  onPressed: () => showAddMissingSheet(context, gap, balance),
                  child: const Text(BalanceText.addIt),
                ),
                GapChoices(gap, currency: balance.account.currency),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
