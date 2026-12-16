import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/time/clock.dart';
import '../../../domain/home/reported_issue.dart';
import '../../../domain/home/safe_calculation.dart';
import '../../../domain/ledger/activity_feed.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../balances/application/balances_providers.dart';
import '../application/home_safe_provider.dart';
import '../application/reported_issues_provider.dart';

String _money(BuildContext context, int minor, [String? currency]) =>
    shownMoney(context, minor, currency: currency, withCurrency: true);

/// One banner for every open issue still shown on Home, below Safe to
/// spend (mockup 08 A). Never stacked; never raised by the app itself.
class OpenIssuesBanner extends ConsumerWidget {
  const OpenIssuesBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = [
      for (final i in ref.watch(openIssuesProvider))
        if (!i.hiddenFromHome) i,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Layout.cardGap),
      child: Card(
        key: const Key('home-open-issues'),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Layout.panelRadius),
          side: BorderSide(color: theme.colorScheme.error),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: Layout.cardPadding,
            vertical: 4,
          ),
          title: Text(
            'Open issues (${shown.length})',
            style: theme.textTheme.titleMedium!.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
          subtitle: Text(
            {for (final i in shown) _scope(i)}.join(' · '),
            style: theme.textTheme.bodySmall!.copyWith(color: colors.textMuted),
          ),
          trailing: Text(
            'Review',
            style: theme.textTheme.labelLarge!.copyWith(color: colors.link),
          ),
          onTap: () => context.push(
            shown.length == 1
                ? AppRoutes.issue(shown.single.id)
                : AppRoutes.issues,
          ),
        ),
      ),
    );
  }
}

String _scope(ReportedIssue i) => [i.subject.label, ?i.accountName].join(' · ');

/// What an issue would be about, filled in from where it was opened.
class IssueDraft {
  const IssueDraft({
    required this.subject,
    required this.from,
    required this.to,
    required this.shownMinor,
    this.accountId,
    this.accountName,
    this.currency,
  });

  final IssueSubject subject;
  final int? accountId;
  final String? accountName;
  final CalendarDate from;
  final CalendarDate to;
  final int shownMinor;
  final String? currency;
}

/// The Issue sheet (mockup 08 C): subject, account, period and the value
/// shown are filled in; expected value and note are optional.
Future<void> showIssueSheet(BuildContext context, IssueDraft draft) =>
    showAppSheet<void>(context: context, builder: (_) => _IssueSheet(draft));

class _IssueSheet extends ConsumerStatefulWidget {
  const _IssueSheet(this.draft);

  final IssueDraft draft;

  @override
  ConsumerState<_IssueSheet> createState() => _IssueSheetState();
}

class _IssueSheetState extends ConsumerState<_IssueSheet> {
  late var _subject = widget.draft.subject;
  late int? _accountId = widget.draft.accountId;
  final _expected = TextEditingController();
  final _note = TextEditingController();
  var _saving = false;

  @override
  void dispose() {
    _expected.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _report() async {
    setState(() => _saving = true);
    final d = widget.draft;
    final overview = ref.read(balancesOverviewProvider).value;
    final account = _accountId == null ? null : overview?.byId(_accountId!);
    final currency =
        account?.opening.currency ?? d.currency ?? BaseCurrency.code;
    final typed = double.tryParse(_expected.text.replaceAll(',', '').trim());
    final now = ref.read(clockProvider)();
    final note = _note.text.trim();
    await ReportedIssues(ref).add(
      ReportedIssue(
        id:
            '${now.microsecondsSinceEpoch.toRadixString(36)}'
            '${Random().nextInt(1 << 20).toRadixString(36)}',
        subject: _subject,
        accountId: _accountId,
        accountName: account?.account.name,
        from: d.from,
        to: d.to,
        shownMinor: d.shownMinor,
        expectedMinor: typed == null ? null : (typed * 100).round(),
        currency: currency,
        note: note.isEmpty ? null : note,
        fingerprint: await fingerprintNow(
          ref,
          accountId: _accountId,
          from: d.from,
          to: d.to,
        ),
        createdAt: now,
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final accounts = [
      for (final a
          in ref.watch(balancesOverviewProvider).value?.accounts ??
              const <AccountBalance>[])
        if (!a.account.hidden) a,
    ];
    return SheetBody(
      title: 'Issue',
      subtitle: 'Stays on this phone',
      children: [
        const SectionLabel('SUBJECT'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in IssueSubject.values)
              ChoiceChip(
                key: Key('issue-subject-${s.name}'),
                label: Text(s.label),
                selected: _subject == s,
                onSelected: (_) => setState(() => _subject = s),
              ),
          ],
        ),
        const SectionLabel('ACCOUNT'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              key: const Key('issue-account-all'),
              label: const Text('All accounts'),
              selected: _accountId == null,
              onSelected: (_) => setState(() => _accountId = null),
            ),
            for (final a in accounts)
              ChoiceChip(
                key: Key('issue-account-${a.account.id}'),
                label: Text(a.account.name),
                selected: _accountId == a.account.id,
                onSelected: (_) => setState(() => _accountId = a.account.id),
              ),
          ],
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Period'),
          subtitle: Text('${shortDate(d.from)} – ${shortDate(d.to)}'),
        ),
        ListTile(
          key: const Key('issue-shown'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Shown'),
          subtitle: Text(_money(context, d.shownMinor, d.currency)),
        ),
        TextField(
          key: const Key('issue-expected'),
          controller: _expected,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Expected (optional)'),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('issue-note'),
          controller: _note,
          decoration: const InputDecoration(labelText: 'Note (optional)'),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: Layout.minTouch,
          child: FilledButton(
            key: const Key('issue-report'),
            onPressed: _saving ? null : _report,
            child: const Text('Report'),
          ),
        ),
      ],
    );
  }
}

/// Safe to spend's calculation (mockup 08 B): the lines Home worked out,
/// each opening its records, and Report issue filled in from them.
class CalculationScreen extends ConsumerWidget {
  const CalculationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final safe = ref.watch(homeSafeProvider);
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final overview = ref.watch(balancesOverviewProvider).value;
    final List<CalcLine> lines;
    String? note;
    CalendarDate from = today.yearMonth.firstDay;
    if (safe.untilNext case final u? when !u.balanceUnknown) {
      final r = untilNextLines(u);
      lines = r.lines;
      note = r.note;
      from = today;
    } else if (safe.monthly case final m?) {
      lines = monthlyLines(m);
      from = m.periodFirst ?? from;
    } else {
      lines = const [];
    }
    final shown = lines.isEmpty ? 0 : lines.last.minor;
    final dayToDay = [
      for (final a in overview?.accounts ?? const <AccountBalance>[])
        if (!a.isSavings && !a.account.hidden) a,
    ];
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Calculation'),
        actions: const [AmountsEye(), SizedBox(width: 8)],
      ),
      body: AmountsHiddenScope(
        child: ListView(
          padding: Layout.screenList(context),
          children: [
            Text(
              'Safe to spend · ${shortDate(today)}',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            if (lines.isEmpty)
              const EmptyNote('Shows once Home has a figure.')
            else
              Card(
                key: const Key('calculation-lines'),
                child: Column(
                  children: [
                    for (final (i, l) in lines.indexed)
                      ListTile(
                        key: Key('calculation-line-$i'),
                        title: Text(
                          l.op.isEmpty ? l.label : '${l.op} ${l.label}',
                        ),
                        trailing: Text(
                          l.op == '÷' ? '${l.minor}' : _money(context, l.minor),
                          style: theme.textTheme.titleSmall,
                        ),
                        onTap: _records(context, l.source, from, today),
                      ),
                  ],
                ),
              ),
            if (note != null) Notice(note),
            if (dayToDay.isNotEmpty) ...[
              const SectionLabel('RECORDS'),
              Card(
                child: Column(
                  children: [
                    for (final a in dayToDay)
                      ListTile(
                        key: Key('calculation-account-${a.account.id}'),
                        title: Text(a.account.name),
                        subtitle: Text(
                          a.check.lastReported == null
                              ? 'No message with a balance'
                              : 'From the ${shortDate(a.check.lastReported!.date)} '
                                    'message + '
                                    '${a.check.sinceLastCheckpoint.length} since',
                        ),
                        trailing: Text(
                          _money(context, a.shownMinor, a.opening.currency),
                        ),
                        onTap: () => context.go(
                          AppRoutes.activityWith(
                            ActivityFilter(accountId: a.account.id),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            OutlinedButton(
              key: const Key('calculation-report'),
              onPressed: () => showIssueSheet(
                context,
                IssueDraft(
                  subject: IssueSubject.safeToSpend,
                  from: from,
                  to: today,
                  shownMinor: shown,
                ),
              ),
              child: const Text('Report issue'),
            ),
          ],
        ),
      ),
    );
  }

  VoidCallback? _records(
    BuildContext context,
    CalcSource source,
    CalendarDate from,
    CalendarDate today,
  ) => switch (source) {
    CalcSource.onHand => () => context.push(AppRoutes.balances),
    CalcSource.bills ||
    CalcSource.budget ||
    CalcSource.setAside => () => context.go(AppRoutes.plan),
    CalcSource.spent => () => context.go(
      AppRoutes.activityWith(
        ActivityFilter(type: ActivityType.spending, from: from, to: today),
      ),
    ),
    CalcSource.result => null,
  };
}

/// Every reported issue, open first.
class IssuesScreen extends ConsumerWidget {
  const IssuesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(reportedIssuesProvider).value ?? const [];
    final open = [
      for (final i in all)
        if (i.open) i,
    ];
    final resolved = [
      for (final i in all)
        if (!i.open) i,
    ];
    Widget tile(ReportedIssue i) => ListTile(
      key: Key('issue-row-${i.id}'),
      title: Text(_scope(i)),
      subtitle: Text(
        [
          shortDate(CalendarDate.local(i.createdAt)),
          if (i.hiddenFromHome && i.open) 'hidden from Home',
          ?i.note,
        ].join(' · '),
      ),
      trailing: Tag(
        i.open ? 'Open' : 'Resolved',
        tone: i.open ? Tone.warning : Tone.success,
      ),
      onTap: () => context.push(AppRoutes.issue(i.id)),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Issues')),
      body: ListView(
        padding: Layout.screenList(context),
        children: [
          if (all.isEmpty) const EmptyNote('No issues reported.'),
          if (open.isNotEmpty) ...[
            SectionLabel('OPEN (${open.length})'),
            Card(child: Column(children: [for (final i in open) tile(i)])),
          ],
          if (resolved.isNotEmpty) ...[
            SectionLabel('RESOLVED (${resolved.length})'),
            Card(child: Column(children: [for (final i in resolved) tile(i)])),
          ],
        ],
      ),
    );
  }
}

/// One issue (mockup 09 E): what was reported, its status, the re-check,
/// links, and Review, Hide from Home and Resolved. Resolved by the person
/// is shown apart from Verified by the engine.
class IssueScreen extends ConsumerWidget {
  const IssueScreen({required this.issueId, super.key});

  final String issueId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(reportedIssuesProvider);
    final issue = all.value?.where((i) => i.id == issueId).firstOrNull;
    if (issue == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Issue')),
        body: all.isLoading
            ? const LoadingView()
            : const EmptyNote('This issue is no longer here.'),
      );
    }
    final check = ref.watch(issueCheckProvider(issueId)).value;
    final store = ReportedIssues(ref);
    final expected = issue.expectedMinor;
    final diff = expected == null ? null : issue.shownMinor - expected;
    void review() => issue.accountId != null
        ? context.push(AppRoutes.balanceCheck)
        : context.go(
            AppRoutes.activityWith(
              ActivityFilter(from: issue.from, to: issue.to),
            ),
          );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Issue'),
        actions: const [AmountsEye(), SizedBox(width: 8)],
      ),
      body: AmountsHiddenScope(
        child: ListView(
          padding: Layout.screenList(context),
          children: [
            Text(
              [
                'Reported ${shortDate(CalendarDate.local(issue.createdAt))}',
                ?issue.accountName,
                '${shortDate(issue.from)} – ${shortDate(issue.to)}',
              ].join(' · '),
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(
                children: [
                  ListTile(
                    key: const Key('issue-summary'),
                    title: Text(
                      diff == null || diff == 0
                          ? issue.subject.label
                          : '${issue.subject.label} · '
                                '${_money(context, diff.abs(), issue.currency)} '
                                '${diff > 0 ? 'over' : 'under'}',
                    ),
                    subtitle: Text(
                      [
                        'Shown ${_money(context, issue.shownMinor, issue.currency)}',
                        if (expected != null)
                          'expected ${_money(context, expected, issue.currency)}',
                        ?issue.note,
                      ].join(' · '),
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    key: const Key('issue-status'),
                    title: const Text('Status'),
                    subtitle: Text(
                      issue.open
                          ? (issue.hiddenFromHome
                                ? 'Open · hidden from Home'
                                : 'Open')
                          : 'Resolved by you · '
                                '${shortDate(CalendarDate.local(issue.resolvedAt!))}',
                    ),
                    trailing: Tag(
                      issue.open ? 'Open' : 'Resolved',
                      tone: issue.open ? Tone.warning : Tone.info,
                    ),
                  ),
                  const Divider(height: 1),
                  ListTile(
                    key: const Key('issue-check'),
                    title: const Text('Changes since report'),
                    subtitle: Text(
                      check == null
                          ? 'Checking'
                          : [
                              check.changed
                                  ? 'Records in this period changed'
                                  : 'No records changed',
                              if (issue.accountId != null)
                                check.verified
                                    ? 'engine: matches latest message'
                                    : 'engine: not reconciled',
                            ].join(' · '),
                    ),
                    trailing: check?.verified ?? false
                        ? const Tag('Verified', tone: Tone.success)
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const Key('issue-review'),
                  onPressed: review,
                  child: const Text('Review'),
                ),
                if (issue.open && !issue.hiddenFromHome)
                  OutlinedButton(
                    key: const Key('issue-hide'),
                    onPressed: () => store.hideFromHome(issue.id),
                    child: const Text('Hide from Home'),
                  ),
                if (issue.open)
                  FilledButton(
                    key: const Key('issue-resolve'),
                    onPressed: () => store.resolve(issue.id),
                    child: const Text('Resolved'),
                  )
                else
                  FilledButton(
                    key: const Key('issue-reopen'),
                    onPressed: () => store.reopen(issue.id),
                    child: const Text('Still wrong'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            const Notice(
              'Resolved means you acknowledged it. Verified means the app '
              'reconciled the account from its messages.',
            ),
          ],
        ),
      ),
    );
  }
}
