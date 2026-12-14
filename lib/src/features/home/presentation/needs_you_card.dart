import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/ledger/ledger_entry.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/marks.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../balances/application/balances_providers.dart';
import '../../income/presentation/what_was_this_sheet.dart';
import '../../plan/application/plan_providers.dart';
import '../../plan/application/salary_confirmation.dart';
import '../application/not_yet_sorted_provider.dart';

/// One thing Home asks first (mockup 01 A).
class NeedsYouItem {
  const NeedsYouItem({
    required this.key,
    required this.title,
    required this.detail,
    required this.action,
    required this.onTap,
  });

  final String key;
  final String title;
  final String detail;
  final String action;
  final void Function(BuildContext context) onTap;
}

/// "Needs you" (mockup 01 A and C): money in not sorted, money in that
/// may be salary, and accounts whose book balance is off, each with the
/// one action that sorts it; "All sorted" when none is waiting. Read from
/// what Home already knows; nothing is decided here.
class NeedsYouCard extends ConsumerWidget {
  const NeedsYouCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sorted = ref.watch(notYetSortedProvider).value;
    final payday = ref.watch(paydayProvider);
    final notSalary = ref.watch(notSalaryProvider).value ?? const <int>{};
    final overview = ref.watch(balancesOverviewProvider).value;
    if (sorted == null || overview == null || payday.isLoading) {
      return const SizedBox.shrink();
    }
    String money(int minor) => shownMoney(context, minor, withCurrency: true);
    final items = <NeedsYouItem>[];
    final count = sorted.messagesToCheck + sorted.peopleNotNamed;
    if (count > 0) {
      items.add(
        NeedsYouItem(
          key: 'sort',
          title: '$count money in, not sorted',
          detail: sorted.amountMinor > 0
              ? money(sorted.amountMinor)
              : 'Messages to check',
          action: 'Sort',
          onTap: (c) => c.push(AppRoutes.thingsToSort),
        ),
      );
    }
    final proposal = payday.value;
    final asked = [
      for (final c in proposal?.candidates ?? const <LedgerEntry>[])
        if (!notSalary.contains(c.id)) c,
    ];
    if (proposal != null && proposal.needsConfirmation && asked.isNotEmpty) {
      final e = asked.last;
      items.add(
        NeedsYouItem(
          key: 'salary',
          title: 'Is this your salary?',
          detail:
              '${money(e.amountMinor)} from ${_from(e)} · '
              '${shortDate(e.date)}',
          action: 'Confirm',
          onTap: (c) => showAppSheet<void>(
            context: c,
            builder: (_) => ConfirmSalarySheet(e),
          ),
        ),
      );
    }
    final off = [
      for (final a in overview.accounts)
        if (a.check.needsALook) a,
    ];
    if (off.isNotEmpty) {
      final first = off.first;
      final n = first.check.gaps.length;
      items.add(
        NeedsYouItem(
          key: 'balance',
          title: 'Book balance is off',
          detail: [
            '${first.account.name}: $n ${n == 1 ? 'item' : 'items'} '
                'unexplained',
            if (off.length > 1) '${off.length - 1} more',
          ].join(' · '),
          action: 'Check',
          onTap: (c) => c.push(AppRoutes.balanceCheck),
        ),
      );
    }
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    if (items.isEmpty) {
      // Only once there is something to have sorted.
      if (overview.accounts.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: Layout.cardGap),
        child: Card(
          key: const Key('home-all-sorted'),
          child: Padding(
            padding: const EdgeInsets.all(Layout.cardPadding),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Tag('All sorted', tone: Tone.success),
                Text(
                  'Nothing to check.',
                  style: theme.textTheme.bodyMedium!.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: Layout.cardGap),
      child: Card(
        key: const Key('home-needs-you'),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Layout.cardPadding,
                ),
                child: Text(
                  'NEEDS YOU · ${items.length}',
                  style: theme.textTheme.labelMedium,
                ),
              ),
              for (final (i, item) in items.indexed) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  key: Key('needs-you-${item.key}'),
                  title: Text(item.title),
                  subtitle: Text(item.detail),
                  trailing: Text(
                    item.action,
                    style: theme.textTheme.labelLarge!.copyWith(
                      color: colors.link,
                    ),
                  ),
                  onTap: () => item.onTap(context),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

String _from(LedgerEntry e) =>
    e.payeeName ?? e.counterpartyName ?? e.note ?? 'someone';

/// Is this your salary? (mockup 01 B): yes files it as salary, so the
/// payday plan may use it; anything else asks what it was, as "What was
/// this?" does. Nothing is filed until the person picks.
class ConfirmSalarySheet extends ConsumerStatefulWidget {
  const ConfirmSalarySheet(this.entry, {super.key});
  final LedgerEntry entry;

  @override
  ConsumerState<ConfirmSalarySheet> createState() => _ConfirmSalaryState();
}

class _ConfirmSalaryState extends ConsumerState<ConfirmSalarySheet> {
  var _saving = false;

  @override
  Widget build(BuildContext context) {
    final e = widget.entry;
    final amount = shownMoney(context, e.amountMinor, withCurrency: true);
    return SheetBody(
      title: 'Is this your salary?',
      subtitle: '${_from(e)} · ${shortDate(e.date)} · $amount',
      children: [
        const Text(
          'If yes, it counts as your payday and is used to work out safe '
          'to spend. Until you say, it is not used for planning.',
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: Layout.minTouch,
          child: FilledButton(
            key: const Key('salary-yes'),
            onPressed: _saving
                ? null
                : () async {
                    setState(() => _saving = true);
                    await confirmSalary(ref, e.id);
                    if (context.mounted) Navigator.of(context).pop();
                  },
            child: const Text('Yes, salary', maxLines: 1),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: Layout.minTouch,
          child: OutlinedButton(
            key: const Key('salary-no'),
            onPressed: () async {
              final nav = Navigator.of(context);
              await declineSalary(ref, e.id);
              nav.pop();
              final under = nav.context;
              if (!under.mounted) return;
              await showWhatWasThis(
                under,
                transactionId: e.id,
                payeeName: _from(e),
                amountMinor: e.amountMinor,
                currency: e.currency,
              );
            },
            child: const Text('No, it was something else', maxLines: 1),
          ),
        ),
      ],
    );
  }
}
