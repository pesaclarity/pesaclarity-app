import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/ledger/activity_feed.dart';
import '../../../domain/ledger/ledger_labels.dart';
import '../../../domain/ledger/ledger_role.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../payees/presentation/transaction_sheet.dart';
import '../application/balance_actions.dart';
import '../application/balances_providers.dart';
import 'balance_text.dart';
import 'balances_screen.dart' show toSortCount, whenLabel;
import 'fuliza_paid.dart';
import 'set_balance_sheet.dart';

/// What an account shows when it opens: its change since the last
/// balance, this month's fees, its newest entries and what can be done
/// with it. In place on Balances; in a sheet from Home and M-Pesa
/// ([inSheet]), where each action closes the sheet first.
class AccountDetail extends ConsumerWidget {
  const AccountDetail(this.balance, {this.inSheet = false, super.key});

  final AccountBalance balance;
  final bool inSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final muted = theme.textTheme.bodySmall!.copyWith(color: colors.textMuted);
    final account = balance.account;
    final currency = balance.opening.currency;
    final today = CalendarDate.local(ref.watch(clockProvider)());
    String money(int minor, {bool withCurrency = false}) => shownMoney(
      context,
      minor,
      currency: currency,
      withCurrency: withCurrency,
    );
    final entries =
        ref.watch(balancesOverviewProvider).value?.entries ?? const [];
    final own = [
      for (final e in entries)
        if (e.accountId == account.id && !e.isBalanceRecord && e.id > 0) e,
    ]..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    final toSort = toSortCount(entries, account.id);
    final last = balance.lastCorrection;

    // The change since the balance its last message printed.
    final reported = balance.check.lastReported;
    final printed =
        reported?.balanceAfterMinor ?? reported?.claimedBalanceMinor;
    // Mid-sentence: "since yesterday", "since Wed 12 Nov".
    String since(DateTime at) =>
        whenLabel(at, today).replaceFirst('Yesterday', 'yesterday');
    final String? change =
        balance.unknown || reported == null || printed == null
        ? null
        : switch (balance.shownMinor - printed) {
            0 => 'No change since ${since(reported.occurredAt)}',
            final d =>
              '${d > 0 ? '+' : '−'}${money(d.abs())} since '
                  '${since(reported.occurredAt)}',
          };

    // This month's fees, as Activity's Fees filter counts them.
    final month = today.yearMonth;
    final fees = ActivityFilter(
      accountId: account.id,
      type: ActivityType.fees,
      from: month.firstDay,
      to: month.lastDay,
    );
    final charged = own.where(fees.matches).toList();
    final feesMinor = charged.fold(
      0,
      (sum, e) =>
          sum +
          switch (roleOf(e)) {
            LedgerRole.fee => e.amountMinor,
            // A charge given back takes off fees (HX-36).
            LedgerRole.feeRefund => feeOf(e) - e.amountMinor,
            _ => feeOf(e),
          },
    );

    // Closes the sheet first when shown in one.
    VoidCallback act(void Function() then) => () {
      if (inSheet) Navigator.pop(context);
      then();
    };

    return Column(
      key: Key('account-detail-${account.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (balance.fulizaOwedMinor > 0) ...[
          Card(
            child: Column(
              children: [
                LabelValueRow(
                  label: BalanceText.inTheWallet,
                  value: money(balance.walletMinor, withCurrency: true),
                ),
                LabelValueRow(
                  label: BalanceText.fulizaOwedLabel,
                  value: money(-balance.fulizaOwedMinor, withCurrency: true),
                ),
                LabelValueRow(
                  label: BalanceText.worth,
                  value: money(balance.heldMinor, withCurrency: true),
                  strong: true,
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                    child: FulizaPaidButton(
                      accountId: account.id,
                      walletMinor: balance.walletMinor,
                      owedMinor: balance.fulizaOwedMinor,
                      currency: currency,
                      onDone: inSheet ? () => Navigator.pop(context) : () {},
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        if (change != null)
          Text(
            change,
            key: Key('account-change-${account.id}'),
            style: theme.textTheme.bodyMedium!.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        if (charged.isNotEmpty)
          InkWell(
            key: Key('account-fees-${account.id}'),
            onTap: act(() => context.go(AppRoutes.activityWith(fees))),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Fees ${money(feesMinor)}',
                            style: TextStyle(
                              color: theme.colorScheme.error,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          TextSpan(
                            text:
                                ' this month · ${charged.length} '
                                '${charged.length == 1 ? 'charge' : 'charges'}',
                            style: TextStyle(color: colors.textMuted),
                          ),
                        ],
                      ),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 18, color: colors.textMuted),
                ],
              ),
            ),
          ),
        const SizedBox(height: 4),
        if (own.isEmpty)
          Text('No transactions yet', style: muted)
        else
          for (final e in own.take(3))
            LedgerRow(
              key: Key('account-entry-${e.id}'),
              gutter: 0,
              title:
                  e.payeeName ??
                  e.counterpartyName ??
                  e.note ??
                  kindLabel(e.kind),
              subtitle: whenLabel(e.occurredAt, today),
              value: '${e.isInflow ? '+' : ''}${money(e.amountMinor)}',
              valueColor: e.isInflow ? colors.successText : null,
              onTap: act(() => showTransactionSheet(context, e.id)),
            ),
        const SizedBox(height: Layout.cardGap),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            LedgerChip(
              key: const Key('account-set-balance'),
              label: BalanceText.setBalance,
              primary: true,
              onPressed: act(() => showSetBalanceSheet(context, balance)),
            ),
            LedgerChip(
              key: const Key('account-see-all'),
              label: 'See all',
              onPressed: act(
                () => context.go(
                  AppRoutes.activityWith(ActivityFilter(accountId: account.id)),
                ),
              ),
            ),
            LedgerChip(
              key: const Key('account-check'),
              label: balance.check.needsALook
                  ? BalanceText.seeTheGap
                  : 'Check balance',
              onPressed: act(() => context.push(AppRoutes.balanceCheck)),
            ),
            if (toSort > 0)
              LedgerChip(
                key: const Key('account-to-sort'),
                label: 'Sort $toSort with no category',
                onPressed: act(
                  () => context.go(
                    AppRoutes.activityWith(
                      ActivityFilter(
                        accountId: account.id,
                        uncategorised: true,
                      ),
                    ),
                  ),
                ),
              ),
            if (last != null)
              LedgerChip(
                key: const Key('account-undo-correction'),
                label: BalanceText.undoCorrection,
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final edits = ref.read(balanceEditsProvider);
                  if (inSheet) Navigator.pop(context);
                  await edits.undoCorrection(last.id);
                  messenger
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      const SnackBar(
                        content: Text(BalanceText.correctionUndone),
                      ),
                    );
                },
              ),
          ],
        ),
      ],
    );
  }
}
