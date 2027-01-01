import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/insights/leakage_assessment.dart';
import '../../../domain/insights/leakage_rules.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_formats.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/beside_or_under.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/insights_providers.dart';
import '../application/leakage_review_providers.dart';

/// Insights › Leakage › Review (mockup 13 A): what the rules found, each
/// with its rule. Nothing counts as leakage until the person confirms it.
class LeakageReviewScreen extends ConsumerWidget {
  const LeakageReviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PesaColors.of(context);
    final async = ref.watch(leakageReviewProvider);
    final findings = async.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Leakage review')),
      body: findings == null
          ? (async.hasError
                ? ErrorView(
                    'The review could not load.',
                    onRetry: () => ref.invalidate(leakageReviewProvider),
                  )
                : const LoadingView())
          : ListView(
              padding: Layout.screenList(context),
              children: [
                if (findings.isEmpty)
                  const EmptyNote('Nothing to review')
                else ...[
                  Text(
                    '${findings.length} potential · '
                    '${_total(context, findings)}',
                    key: const Key('leakage-review-total'),
                    style: TextStyle(color: colors.textMuted),
                  ),
                  const SizedBox(height: 12),
                  GroupedSection(
                    children: [
                      for (final (i, f) in findings.indexed)
                        ListTile(
                          key: Key('leakage-finding-$i'),
                          title: Text(leakageTitle(f)),
                          subtitle: Text(leakageSummary(context, f)),
                          trailing: _RuleBadge(f.rule),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => LeakageEvidenceScreen(f),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Rules only suggest. Confirmed items count as leakage; '
                  'dismissed ones stay dismissed unless the evidence changes.',
                  style: TextStyle(color: colors.textMuted),
                ),
              ],
            ),
    );
  }

  static String _total(BuildContext context, List<LeakageFinding> findings) {
    final currencies = {for (final f in findings) f.currency};
    if (currencies.length != 1) return 'several currencies';
    return shownMoney(
      context,
      findings.fold(0, (s, f) => s + f.amountMinor),
      currency: currencies.single,
      withCurrency: true,
    );
  }
}

/// The rule's question, as a short title.
String leakageTitle(LeakageFinding f) => switch (f.rule) {
  'R1' => 'Duplicate charge?',
  'R4' => 'Many withdrawals',
  'R5' => 'Fuliza every month',
  _ => 'Potential leakage',
};

/// One line of evidence for the queue.
String leakageSummary(BuildContext context, LeakageFinding f) {
  String money(int minor) =>
      shownMoney(context, minor, currency: f.currency, withCurrency: true);
  switch (f.rule) {
    case 'R1':
      final [a, b] = f.evidence;
      final minutes = b.occurredAt.difference(a.occurredAt).inMinutes;
      final gap = minutes < 1 ? 'under a minute' : '$minutes min';
      return '${b.payeeName ?? 'Same payee'} ${money(b.amountMinor)} twice, '
          '$gap apart · ${shortDate(CalendarDate.local(b.occurredAt))}';
    case 'R4':
      final fees = f.evidence.fold(0, (s, e) => s + e.feeMinor);
      return '${f.evidence.length} withdrawals cost ${money(fees)}; '
          'one would cost about ${money(f.comparedMinor ?? 0)}';
    case 'R5':
      final months = {
        for (final e in f.evidence)
          (e.occurredAt.toLocal().year, e.occurredAt.toLocal().month),
      };
      return 'Charges in ${months.length} of last 4 months · '
          '${money(f.amountMinor)}';
  }
  return money(f.amountMinor);
}

/// Why the rule raised it.
String _reason(LeakageFinding f) => switch (f.rule) {
  'R1' => 'Same payee and amount within 10 minutes, different receipts.',
  'R4' =>
    'Several withdrawals in one month cost more in fees than one '
        'withdrawal would have. Only the difference is counted.',
  'R5' =>
    'Fuliza charges in at least 3 of the last 4 months. Borrowing now and '
        'then is a normal cost; a monthly habit may not be.',
  _ => 'A rule raised it.',
};

/// What dismissing says.
String _dismissal(LeakageFinding f) => switch (f.rule) {
  'R1' => 'it was two purchases',
  'R4' => 'they were needed',
  'R5' => 'it was planned',
  _ => 'not leakage',
};

class _RuleBadge extends StatelessWidget {
  const _RuleBadge(this.rule);

  final String rule;

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    return Semantics(
      label: 'Rule $rule',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: colors.textMuted),
        ),
        child: Text(rule, style: Theme.of(context).textTheme.labelLarge),
      ),
    );
  }
}

/// Insights › Leakage › Review › one finding (mockup 13 B): the reason and
/// every transaction behind it, then Confirm or Dismiss.
class LeakageEvidenceScreen extends ConsumerStatefulWidget {
  const LeakageEvidenceScreen(this.finding, {super.key});

  final LeakageFinding finding;

  @override
  ConsumerState<LeakageEvidenceScreen> createState() =>
      _LeakageEvidenceScreenState();
}

class _LeakageEvidenceScreenState extends ConsumerState<LeakageEvidenceScreen> {
  bool _busy = false;

  Future<void> _decide(LeakageState state) async {
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final f = widget.finding;
    try {
      await decideLeakage(
        ref,
        f,
        state,
        reason: state == LeakageState.dismissed ? _dismissal(f) : null,
      );
      ref.invalidate(insightsSummaryProvider);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            state == LeakageState.confirmed
                ? 'Counted as leakage'
                : 'Dismissed',
          ),
        ),
      );
      navigator.pop();
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: ProblemNote('That could not be saved.')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.finding;
    final colors = PesaColors.of(context);
    final counted = {for (final t in f.targets) t.transactionId: t.amountMinor};
    String money(int minor) =>
        shownMoney(context, minor, currency: f.currency, withCurrency: true);
    return Scaffold(
      appBar: AppBar(title: Text(leakageTitle(f))),
      body: ListView(
        padding: Layout.screenList(context),
        children: [
          GroupedSection(
            children: [
              ListTile(
                title: Text(
                  'Reason',
                  style: TextStyle(color: colors.textMuted),
                ),
                subtitle: Text(
                  _reason(f),
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              for (final e in f.evidence)
                ListTile(
                  // The amount moves under the receipt at larger text, where
                  // the receipt number would otherwise break.
                  title: BesideOrUnder(
                    gap: 12,
                    leadMinWidth: RowName.widestWord(
                      context,
                      [?e.receiptNo, formatTime(e.occurredAt)].join(' · '),
                      Theme.of(context).textTheme.bodyLarge,
                    ),
                    lead: Text(
                      [?e.receiptNo, formatTime(e.occurredAt)].join(' · '),
                    ),
                    end: Text(
                      money(f.rule == 'R1' ? e.amountMinor : e.feeMinor),
                      style: TextStyle(
                        fontWeight: counted.containsKey(e.id)
                            ? FontWeight.w700
                            : null,
                      ),
                    ),
                  ),
                  subtitle: Text(
                    [
                      ?e.payeeName,
                      shortDate(CalendarDate.local(e.occurredAt)),
                      if (f.rule != 'R1') 'fee ${money(e.feeMinor)}',
                    ].join(' · '),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Counts ${money(f.amountMinor)} if confirmed. Nothing in your '
            'balances or records changes.',
            style: TextStyle(color: colors.textMuted),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('leakage-confirm'),
            onPressed: _busy ? null : () => _decide(LeakageState.confirmed),
            child: const Text('Confirm leakage'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('leakage-dismiss'),
            onPressed: _busy ? null : () => _decide(LeakageState.dismissed),
            child: Text('Dismiss · ${_dismissal(f)}'),
          ),
        ],
      ),
    );
  }
}
