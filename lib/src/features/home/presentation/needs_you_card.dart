import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/home/home_health.dart';
import '../../../domain/home/reported_issue.dart';
import '../../../domain/ledger/balance_check.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/time/calendar.dart';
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
import '../../review/application/review_providers.dart';
import '../application/home_period_providers.dart';
import '../application/not_yet_sorted_provider.dart';
import '../application/reported_issues_provider.dart';
import 'reported_issues_screens.dart';

/// One row of Financial health.
class NeedsYouItem {
  const NeedsYouItem({
    required this.key,
    required this.title,
    required this.detail,
    required this.action,
    required this.onTap,
    this.ok = false,
    this.important = false,
  });

  final String key;
  final String title;
  final String detail;
  final String action;
  final void Function(BuildContext context) onTap;

  /// Shows a green OK tag instead of an action.
  final bool ok;

  /// Titled in the error colour: worth a look soon. Never interrupts.
  final bool important;
}

/// Financial health (mockup 01 B): one compact section below Home's main
/// figures. Balances are judged on the latest reported balance only
/// ([AccountCheck.currentGap]); earlier differences are counted once and
/// open the balance check, which lists them. Money in to sort, messages to
/// check and the salary question follow, each with the one action that
/// sorts it. Read from what Home already knows; nothing is decided here.
class FinancialHealthCard extends ConsumerWidget {
  const FinancialHealthCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sorted = ref.watch(notYetSortedProvider).value;
    final payday = ref.watch(paydayProvider);
    final notSalary = ref.watch(notSalaryProvider).value ?? const <int>{};
    final overview = ref.watch(balancesOverviewProvider).value;
    if (sorted == null || overview == null || payday.isLoading) {
      return const SizedBox.shrink();
    }
    String money(int minor, [String? currency]) =>
        shownMoney(context, minor, currency: currency, withCurrency: true);
    final items = <NeedsYouItem>[];
    final reported = [
      for (final a in overview.accounts)
        if (a.check.lastReported != null && !a.account.hidden) a,
    ];
    final off = [
      for (final a in reported)
        if (a.check.currentGap != null) a,
    ];
    if (off.isNotEmpty) {
      final first = off.first;
      final gap = first.check.currentGap!;
      items.add(
        NeedsYouItem(
          key: 'balance',
          title: 'Reported balances',
          detail: [
            '${first.account.name} latest balance is off by '
                '${money(gap.gapMinor.abs(), first.opening.currency)}',
            if (off.length > 1) '${off.length - 1} more',
          ].join(' · '),
          action: 'Check',
          // A significant gap is marked, still only here (10-significance).
          important:
              significanceOf(gap, first.opening.currency) ==
              GapSignificance.significant,
          onTap: (c) => c.push(AppRoutes.balanceCheck),
        ),
      );
    } else if (reported.isNotEmpty) {
      final first = reported.first;
      items.add(
        NeedsYouItem(
          key: 'balance',
          title: 'Reported balances',
          detail: reported.length == 1
              ? '${first.account.name} matches its latest message '
                    '(${shortDate(first.check.lastReported!.date)})'
              : 'Every account matches its latest message',
          action: 'OK',
          ok: true,
          onTap: (c) => c.push(AppRoutes.balances),
        ),
      );
    }
    // A current difference no known pattern explains, graded (doc 10 §1).
    final unexplained = [
      for (final a in off)
        if (a.check.currentGap!.hints.first.cause == GapCause.missed) a,
    ];
    if (unexplained.isNotEmpty) {
      final a = unexplained.first;
      final gap = a.check.currentGap!;
      final grade = significanceOf(gap, a.opening.currency);
      items.add(
        NeedsYouItem(
          key: 'unexplained',
          title: 'Unexplained differences (${unexplained.length})',
          detail: [
            a.account.name,
            money(gap.gapMinor.abs(), a.opening.currency),
            grade.name,
          ].join(' · '),
          action: 'Check',
          important: grade == GapSignificance.significant,
          onTap: (c) => c.push(AppRoutes.balanceCheck),
        ),
      );
    }
    // Own transfers with a side missing, current or earlier.
    final unmatched = [
      for (final a in reported)
        for (final g in a.check.gaps)
          if (g.hints.any((h) => h.cause == GapCause.unpairedTransfer)) g,
    ];
    if (unmatched.isNotEmpty) {
      final e = unmatched.last.hints
          .firstWhere((h) => h.cause == GapCause.unpairedTransfer)
          .entries
          .firstOrNull;
      items.add(
        NeedsYouItem(
          key: 'transfers',
          title: 'Unmatched transfers (${unmatched.length})',
          detail: e == null
              ? 'A transfer with a side missing'
              : '${money(e.amountMinor)} · ${shortDate(e.date)}',
          action: 'Match',
          onTap: (c) => c.push(AppRoutes.balanceCheck),
        ),
      );
    }
    final pending = ref.watch(pendingReviewProvider).value ?? const [];
    final unread = pending.where(isUnreadMpesaTransaction).length;
    if (unread > 0) {
      items.add(
        NeedsYouItem(
          key: 'unread',
          title: unread == 1
              ? 'Unread messages (1)'
              : 'Unread messages ($unread)',
          detail:
              'Recognised, but the amount or balance could not be read. '
              'Balances may be incomplete until checked.',
          action: 'Check',
          important: true,
          onTap: (c) => c.push(AppRoutes.thingsToSort),
        ),
      );
    }
    final count = sorted.messagesToCheck + sorted.peopleNotNamed;
    if (count > 0) {
      items.add(
        NeedsYouItem(
          key: 'sort',
          title: 'Money in to sort ($count)',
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
          title: 'Salary check',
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
    final earlier = [for (final a in reported) ...a.check.earlierGaps];
    if (earlier.isNotEmpty) {
      final n = earlier.length;
      items.add(
        NeedsYouItem(
          key: 'earlier',
          title: 'Lineage gaps ($n)',
          detail:
              '${shortDate(earlier.last.to.date)} · does not affect '
              "today's balance",
          action: 'Details',
          onTap: (c) => c.push(AppRoutes.balanceCheck),
        ),
      );
    }
    final issues = ref.watch(openIssuesProvider);
    if (issues.isNotEmpty) {
      final hidden = issues.where((i) => i.hiddenFromHome).length;
      items.add(
        NeedsYouItem(
          key: 'issues',
          title: 'Open issues (${issues.length})',
          detail: hidden > 0
              ? '$hidden hidden from Home, still open'
              : 'Reported by you',
          action: 'Open',
          onTap: (c) => c.push(AppRoutes.issues),
        ),
      );
    }
    final today = CalendarDate.local(ref.watch(clockProvider)());
    // Filled in with the period's money out, as Home shows it.
    final period = ref.watch(homeSincePaydayViewProvider).value;
    items.add(
      NeedsYouItem(
        key: 'report',
        title: 'Report issue',
        detail: 'A total, balance or category',
        action: 'Report',
        onTap: (c) => showIssueSheet(
          c,
          IssueDraft(
            subject: IssueSubject.moneyOut,
            from: period?.span.first ?? today.yearMonth.firstDay,
            to: period?.span.last ?? today,
            shownMinor: period?.sums.outMinor ?? 0,
          ),
        ),
      ),
    );
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Layout.cardGap),
      child: Card(
        key: const Key('home-financial-health'),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Layout.cardPadding,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    'FINANCIAL HEALTH',
                    style: theme.textTheme.labelMedium,
                  ),
                ),
              ),
              for (final (i, item) in items.indexed) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  key: Key('needs-you-${item.key}'),
                  title: Text(
                    item.title,
                    style: item.important
                        ? TextStyle(color: theme.colorScheme.error)
                        : null,
                  ),
                  subtitle: Text(item.detail),
                  trailing: item.ok
                      ? const Tag('OK', tone: Tone.success)
                      : Text(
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
