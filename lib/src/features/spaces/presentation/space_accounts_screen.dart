import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/balance_visibility.dart' show maskedDigits;
import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../domain/spaces/account_ownership.dart';
import '../../../domain/spaces/move_outcome.dart';
import '../../../domain/spaces/space.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../shared/widgets/value_tile.dart';
import '../application/move_note.dart';
import '../application/space_accounts.dart';
import '../application/spaces_providers.dart';

/// Account ownership (D-22, 27a): every account and the space it counts
/// in, grouped by space, with those nobody owns yet first. Personal keeps
/// it.
class SpaceAccountsScreen extends ConsumerWidget {
  const SpaceAccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(spaceAccountsProvider);
    final spaces = ref.watch(spacesProvider).value ?? const <Space>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Account ownership')),
      body: switch (async) {
        AsyncData(:final value) => _Groups(value, spaces),
        AsyncError() => const EmptyNote('Account ownership could not be read.'),
        _ => const LoadingView(),
      },
    );
  }
}

class _Groups extends StatelessWidget {
  const _Groups(this.accounts, this.spaces);

  final List<SpaceAccount> accounts;
  final List<Space> spaces;

  @override
  Widget build(BuildContext context) {
    final ids = {for (final s in spaces) s.id};
    final businesses = spaces.where((s) => s.id != personalSpaceId).length;
    final noSpace = <SpaceAccount>[];
    final shared = <SpaceAccount>[];
    final bySpace = <String, List<SpaceAccount>>{};
    for (final a in accounts) {
      if (a.state == OwnerState.shared) {
        shared.add(a);
      } else if (a.state == OwnerState.unassigned || !ids.contains(a.spaceId)) {
        noSpace.add(a);
      } else {
        bySpace.putIfAbsent(a.spaceId!, () => []).add(a);
      }
    }
    Widget row(SpaceAccount a, {String? detail}) {
      final moving = a.moving;
      final subtitle = moving != null && moving.total > 0
          ? movingNote(moving.done, moving.total)
          : detail ?? a.detail;
      final tile = ValueTile(
        key: Key('space-account-${a.identity}'),
        leading: InitialsBadge(a.name.characters.first.toUpperCase()),
        title: Text(a.name),
        subtitle: subtitle == null ? null : Text(subtitle),
        trailing: moving == null
            ? const Icon(Icons.chevron_right)
            : Text(
                'Not confirmed',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
        onTap: () => changeOwner(context, a, spaces),
      );
      if (moving == null) return tile;
      // A light tint, as on the approved mockup, under the tile's own ink.
      return Material(
        color: Theme.of(context).colorScheme.error.withValues(alpha: 0.05),
        child: tile,
      );
    }

    List<Widget> group(String title, List<SpaceAccount> rows) => rows.isEmpty
        ? const []
        : ledgerGroup(title: title, note: '${rows.length}', [
            for (final a in rows)
              row(
                a,
                detail:
                    a.state == OwnerState.unassigned && a.paymentsIn.count > 0
                    ? [?a.detail, _paymentsIn(a.paymentsIn.count)].join(' · ')
                    : null,
              ),
          ]);
    String sharedDetail(SpaceAccount a) => [
      ?a.detail,
      if (businesses > 1)
        'with ${_nameOf(spaces, a.spaceId!)} by your rules'
      else
        'by your rules',
    ].join(' · ');
    if (accounts.isEmpty) {
      return const EmptyNote('No accounts read from messages yet.');
    }
    return LedgerPageList(
      lazy: false,
      top: 0,
      children: [
        _StoppedMoves(spaces),
        ...group('Unassigned accounts', noSpace),
        for (final s in spaces)
          ...group(
            s.id == personalSpaceId ? s.name : '${s.name} · ${s.kind.label}',
            bySpace[s.id] ?? const [],
          ),
        if (shared.isNotEmpty)
          ...ledgerGroup(title: 'Shared', note: '${shared.length}', [
            for (final a in shared) row(a, detail: sharedDetail(a)),
          ]),
        if (accounts.any((a) => a.moving != null))
          const LedgerNote(
            'Ownership is confirmed only after every transaction has moved '
            'and been checked. If the app stops, it finishes on next open.',
            icon: Icons.info_outline,
            key: Key('ownership-confirmed-note'),
          ),
      ],
    );
  }
}

/// Moves to check (D-41): each move between spaces that stopped, why, and
/// the person's three ways to settle it. Nothing when none stopped.
class _StoppedMoves extends ConsumerWidget {
  const _StoppedMoves(this.spaces);

  final List<Space> spaces;

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final moves = ref.watch(stoppedMovesProvider).value ?? const [];
    if (moves.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    Future<void> settle(StoppedMove m, MoveSettlement how) async {
      final messenger = ScaffoldMessenger.of(context);
      final container = ProviderScope.containerOf(context, listen: false);
      bool done;
      try {
        done = await settleStoppedMove(container, m, how);
      } on Object {
        done = false;
      }
      container
        ..invalidate(spaceAccountsProvider)
        ..invalidate(stoppedMovesProvider);
      if (how == MoveSettlement.tryAgain) {
        showNoteOn(
          messenger,
          done ? 'Moved.' : 'It stopped again. It still counts once.',
        );
      } else if (!done) {
        showNoteOn(messenger, 'That could not be done. Nothing changed.');
      }
    }

    Widget card(StoppedMove m) {
      final from = _nameOf(spaces, m.fromSpaceId);
      final to = _nameOf(spaces, m.toSpaceId);
      final day = m.occurredAt.toLocal();
      return Padding(
        key: Key('stopped-move-${m.operationId}'),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The amount goes under the name when both do not fit on one
            // line (large text), so no word is broken.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text(
                    m.name ?? 'Transaction',
                    style: theme.textTheme.titleMedium,
                  ),
                  Text(
                    '${m.currency} '
                    '${_plain(context, m.amountMinor, m.currency)}',
                    style: theme.textTheme.titleMedium,
                  ),
                ],
              ),
            ),
            Text(
              '${day.day} ${_months[day.month - 1]} · $from to $to',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text(stoppedMoveNote(m, from, to)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  key: Key('stopped-move-keep-${m.operationId}'),
                  onPressed: () => settle(m, MoveSettlement.keepHere),
                  child: Text('Keep in $from'),
                ),
                if (m.canUseCopy)
                  OutlinedButton(
                    key: Key('stopped-move-copy-${m.operationId}'),
                    onPressed: () => settle(m, MoveSettlement.useCopy),
                    child: const Text('Use the copy'),
                  ),
                OutlinedButton(
                  key: Key('stopped-move-again-${m.operationId}'),
                  onPressed: () => settle(m, MoveSettlement.tryAgain),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: ledgerGroup(title: 'Moves to check', note: '${moves.length}', [
        for (final m in moves) card(m),
      ]),
    );
  }
}

/// An amount as Move preview and Not yet sorted show it: "48,600.00",
/// masked while amounts are hidden.
String _plain(BuildContext context, int minor, String currency) =>
    AmountsHidden.of(context)
    ? maskedDigits
    : formatMoney(
        Money(minor, currency: currency),
        withCurrency: false,
        alwaysShowMinorUnits: true,
      );

String _paymentsIn(int count) =>
    count == 1 ? '1 payment in' : '$count payments in';

String _nameOf(List<Space> spaces, String id) =>
    spaces.where((s) => s.id == id).firstOrNull?.name ?? 'a deleted space';

/// Asks which space [account] belongs to, then previews the change.
Future<void> changeOwner(
  BuildContext context,
  SpaceAccount account,
  List<Space> spaces,
) async {
  final choice = await showAppSheet<OwnerChoice>(
    context: context,
    builder: (_) => _SpaceSheet(account, spaces),
  );
  if (choice == null || !context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          MovePreviewScreen(account: account, choice: choice, spaces: spaces),
    ),
  );
}

class _SpaceSheet extends StatefulWidget {
  const _SpaceSheet(this.account, this.spaces);

  final SpaceAccount account;
  final List<Space> spaces;

  @override
  State<_SpaceSheet> createState() => _SpaceSheetState();
}

class _SpaceSheetState extends State<_SpaceSheet> {
  late final OwnerChoice _was = OwnerChoice.of(widget.account);
  late OwnerChoice _choice = _was;

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    final businesses = [
      for (final s in widget.spaces)
        if (s.id != personalSpaceId) s,
    ];
    final options = <(OwnerChoice, String, String?)>[
      for (final s in widget.spaces)
        (
          OwnerChoice.space(s.id),
          s.name,
          s.id == personalSpaceId ? null : s.kind.label,
        ),
      // A line or an institution can be shared by the rules; a till, a
      // paybill, a Pochi or a product is one space's.
      if (account.ruleKey != null)
        for (final b in businesses)
          (
            OwnerChoice.shared(b.id),
            businesses.length == 1 ? 'Shared' : 'Shared with ${b.name}',
            'By your rules',
          ),
      (const OwnerChoice.noSpace(), 'No space yet', 'Counts in Personal'),
    ];
    return SheetBody(
      title: 'Space',
      subtitle: [account.name, ?account.detail].join(' · '),
      children: [
        RadioGroup<OwnerChoice>(
          groupValue: _choice,
          onChanged: (v) => setState(() => _choice = v ?? _choice),
          child: Column(
            children: [
              for (final (choice, title, subtitle) in options)
                RadioListTile<OwnerChoice>(
                  key: Key(
                    'space-choice-${choice.state.name}-${choice.spaceId}',
                  ),
                  value: choice,
                  contentPadding: EdgeInsets.zero,
                  title: Text(title),
                  subtitle: subtitle == null ? null : Text(subtitle),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        FilledButton(
          key: const Key('space-sheet-preview'),
          onPressed: _choice == _was
              ? null
              : () => Navigator.of(context).pop(_choice),
          child: const Text('Preview'),
        ),
      ],
    );
  }
}

/// What is said once the change is made, beside its Undo.
String _madeNote(SpaceAccount account, OwnerChoice choice, List<Space> s) =>
    switch (choice.state) {
      OwnerState.exclusive =>
        '${account.name} now counts in ${_nameOf(s, choice.spaceId!)}.',
      OwnerState.shared =>
        '${account.name} is now shared with ${_nameOf(s, choice.spaceId!)}.',
      OwnerState.unassigned => '${account.name} now has no space.',
    };

/// Makes [choice] [account]'s owner, then offers Undo for a few seconds.
Future<void> makeOwnerChange(
  BuildContext context,
  SpaceAccount account,
  OwnerChoice choice,
  List<Space> spaces,
) async {
  final messenger = ScaffoldMessenger.of(context);
  // Undo outlives the screen that asked: the app's providers, not the
  // screen's ref.
  final container = ProviderScope.containerOf(context, listen: false);
  final service = container.read(spaceAccountsServiceProvider);
  void refresh() {
    container
      ..invalidate(spaceAccountsProvider)
      ..invalidate(unsortedAccountsProvider);
  }

  final OwnerChange change;
  try {
    change = await service.change(account, choice);
  } on Object {
    // The owner is kept not confirmed before anything moves (D-41): what
    // moved stays moved, and the next start carries on.
    refresh();
    showNoteOn(
      messenger,
      'That stopped part way. What moved stays moved; the rest moves when '
      'the app opens again.',
    );
    return;
  }
  refresh();
  final left = change.open;
  showNoteOn(
    messenger,
    [
      _madeNote(account, choice, spaces),
      if (left > 0)
        left == 1
            ? '1 payment still to move.'
            : '$left payments still to move.',
    ].join(' '),
    action: 'Undo',
    onAction: () async {
      try {
        final back = await service.undoChange(account, choice, change.previous);
        final open =
            (back[MoveOutcome.waiting] ?? 0) + (back[MoveOutcome.stopped] ?? 0);
        if (open > 0) {
          showNoteOn(
            messenger,
            'Undone, but $open ${open == 1 ? 'payment' : 'payments'} still to move back.',
          );
        }
      } on Object {
        showNoteOn(
          messenger,
          'Undo stopped part way. What moved back stays; check each space.',
        );
      }
      refresh();
    },
  );
}

/// Move preview (R-15): what a change of owner moves, before it is made.
class MovePreviewScreen extends ConsumerStatefulWidget {
  const MovePreviewScreen({
    required this.account,
    required this.choice,
    required this.spaces,
    super.key,
  });

  final SpaceAccount account;
  final OwnerChoice choice;
  final List<Space> spaces;

  @override
  ConsumerState<MovePreviewScreen> createState() => _MovePreviewState();
}

class _MovePreviewState extends ConsumerState<MovePreviewScreen> {
  late final Future<MovePreview> _preview = ref
      .read(spaceAccountsServiceProvider)
      .preview(widget.account, widget.choice);
  var _moving = false;

  String _amount(int minor, {bool out = false}) =>
      _plain(context, out ? -minor : minor, widget.account.currency);

  static String _sends(int n, String way) =>
      '$n ${n == 1 ? 'send' : 'sends'} $way Personal';

  Future<void> _move() async {
    setState(() => _moving = true);
    final navigator = Navigator.of(context);
    await makeOwnerChange(
      context,
      widget.account,
      widget.choice,
      widget.spaces,
    );
    if (mounted) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final account = widget.account;
    final choice = widget.choice;
    final target = paymentsGoTo(account, choice.state, choice.countsIn);
    final to = _nameOf(widget.spaces, target);
    final from = _nameOf(widget.spaces, account.homeSpaceId ?? target);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          target == account.homeSpaceId ? 'Stays in $to' : 'Move to $to',
        ),
      ),
      body: FutureBuilder<MovePreview>(
        future: _preview,
        builder: (context, snap) {
          if (snap.hasError) {
            return const EmptyNote('The preview could not be worked out.');
          }
          final p = snap.data;
          if (p == null) return const LoadingView();
          final moving = p.moving;
          return LedgerPageList(
            lazy: false,
            top: 0,
            children: [
              ...ledgerGroup(title: account.name, [
                ValueTile(
                  key: const Key('preview-count'),
                  title: const Text('Transactions'),
                  subtitle: Text('From $from'),
                  trailing: Text('${p.total + p.held.length}'),
                ),
              ]),
              if (moving.count > 0 ||
                  p.held.isNotEmpty ||
                  p.needsCategory.isNotEmpty ||
                  p.noCategoryIn > 0)
                ...ledgerGroup([
                  if (moving.count > 0) ...[
                    ValueTile(
                      key: const Key('preview-moving'),
                      title: Text(
                        '${moving.count} ${moving.count == 1 ? 'moves' : 'move'}',
                      ),
                      subtitle: const Text(
                        'With tags, splits and edit history',
                      ),
                    ),
                    ValueTile(
                      title: const Text('Money in'),
                      trailing: Text(_amount(moving.inMinor)),
                    ),
                    ValueTile(
                      title: const Text('Money out'),
                      trailing: Text(_amount(moving.outMinor, out: true)),
                    ),
                  ],
                  if (p.held.isNotEmpty)
                    ValueTile(
                      key: const Key('preview-held'),
                      title: Text(
                        '${p.held.length} '
                        '${p.held.length == 1 ? 'stays' : 'stay'}',
                      ),
                      subtitle: Text(heldNote(p.held)),
                    ),
                  if (p.needsCategory.isNotEmpty)
                    ValueTile(
                      key: const Key('preview-needs-category'),
                      title: Text(
                        '${p.needsCategory.length} '
                        '${p.needsCategory.length == 1 ? 'needs' : 'need'} '
                        'a category',
                      ),
                      subtitle: Text(missingCategoryNote(p.needsCategory, to)),
                    ),
                  if (p.noCategoryIn > 0)
                    ValueTile(
                      key: const Key('preview-no-category-in'),
                      title: Text('${p.noCategoryIn} money in, no category'),
                      subtitle: Text(
                        'Wait for review in $to. Not counted as '
                        '${target == personalSpaceId ? 'income' : 'revenue'}.',
                      ),
                    ),
                ], title: 'What happens'),
              if (p.total == 0 && p.held.isEmpty)
                const LedgerNote('No transactions move.'),
              if (p.putIn.count > 0 || p.paidYourself.count > 0)
                ...ledgerGroup(title: 'Between spaces', [
                  if (p.putIn.count > 0)
                    ValueTile(
                      key: const Key('preview-put-in'),
                      title: const Text('Put money in'),
                      subtitle: Text(_sends(p.putIn.count, 'from')),
                      trailing: Text(_amount(p.putIn.inMinor)),
                    ),
                  if (p.paidYourself.count > 0)
                    ValueTile(
                      key: const Key('preview-pay-yourself'),
                      title: const Text('Pay yourself'),
                      subtitle: Text(_sends(p.paidYourself.count, 'to')),
                      trailing: Text(
                        _amount(p.paidYourself.inMinor, out: true),
                      ),
                    ),
                ]),
              if (p.kept > 0)
                ...ledgerGroup(title: 'Kept', [
                  ValueTile(
                    key: const Key('preview-kept'),
                    title: const Text('Your earlier choices'),
                    subtitle: const Text('Stay where you put them'),
                    trailing: Text('${p.kept}'),
                  ),
                ]),
              if (p.balanceMinor case final balance?)
                ...ledgerGroup(title: 'Balance', [
                  ValueTile(
                    title: const Text('Last balance read'),
                    trailing: Text(
                      AmountsHidden.of(context)
                          ? '${account.currency} $maskedDigits'
                          : formatMoney(
                              Money(balance, currency: account.currency),
                              alwaysShowMinorUnits: true,
                            ),
                    ),
                  ),
                ]),
              LedgerActions(
                top: 18,
                children: [
                  FilledButton(
                    key: const Key('preview-move'),
                    onPressed: _moving ? null : _move,
                    child: Text(p.total > 0 ? 'Move ${p.total}' : 'Save'),
                  ),
                  OutlinedButton(
                    onPressed: _moving
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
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

/// Not yet sorted's question for each account found in Personal that
/// nobody owns yet (D-23): its first business, Personal, or another space
/// on the Space sheet. Asked once: an answer makes it the person's.
class NewAccountsAsk extends ConsumerWidget {
  const NewAccountsAsk({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(unsortedAccountsProvider).value ?? const [];
    final spaces = ref.watch(spacesProvider).value ?? const <Space>[];
    final business = spaces.where((s) => s.id != personalSpaceId).firstOrNull;
    if (accounts.isEmpty || business == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final a in accounts)
          ...ledgerGroup(title: ['New account', ?a.number].join(' · '), [
            ValueTile(
              key: Key('new-account-${a.identity}'),
              leading: InitialsBadge(a.name.characters.first.toUpperCase()),
              title: Text(a.name),
              subtitle: a.paymentsIn.count == 0
                  ? null
                  : Text(_paymentsIn(a.paymentsIn.count)),
              trailing: a.paymentsIn.count == 0
                  ? null
                  : Text(_plain(context, a.paymentsIn.inMinor, a.currency)),
            ),
            LedgerActions(
              children: [
                FilledButton(
                  key: Key('new-account-${a.identity}-business'),
                  onPressed: () => makeOwnerChange(
                    context,
                    a,
                    OwnerChoice.space(business.id),
                    spaces,
                  ),
                  child: Text(business.name),
                ),
                OutlinedButton(
                  key: Key('new-account-${a.identity}-personal'),
                  onPressed: () => makeOwnerChange(
                    context,
                    a,
                    const OwnerChoice.space(personalSpaceId),
                    spaces,
                  ),
                  child: const Text('Personal'),
                ),
                TextButton(
                  key: Key('new-account-${a.identity}-other'),
                  onPressed: () => changeOwner(context, a, spaces),
                  child: const Text('Other'),
                ),
              ],
            ),
          ]),
      ],
    );
  }
}

/// On a payment whose account has no space yet (D-24): its money counts in
/// Personal until the person chooses, once for the whole account, never
/// one payment at a time.
class OwnerNotConfirmed extends ConsumerWidget {
  const OwnerNotConfirmed({required this.accountId, super.key});

  final int accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = (ref.watch(unsortedAccountsProvider).value ?? const [])
        .where((a) => a.accountId == accountId)
        .firstOrNull;
    if (account == null) return const SizedBox.shrink();
    final spaces = ref.watch(spacesProvider).value ?? const <Space>[];
    return Card(
      child: ListTile(
        key: const Key('owner-not-confirmed'),
        title: const Text('Owner not confirmed'),
        subtitle: Text('${account.name} counts in Personal for now'),
        trailing: const TrailingLink('Choose'),
        onTap: () => changeOwner(context, account, spaces),
      ),
    );
  }
}

/// Why the payments that stay are held, for the Move preview: what holds
/// them, and that a link the person made is undone first. One kept with a
/// savings account the app keeps cannot be unlinked.
@visibleForTesting
String heldNote(List<String> held) {
  final why = {
    for (final h in held) h == 'an invoice payment' ? 'an invoice' : h,
  }.toList();
  final by = why.length == 1
      ? why.single
      : '${why.sublist(0, why.length - 1).join(', ')} or ${why.last}';
  final unlink = why.contains('a savings account')
      ? ''
      : ' Unlink ${held.length == 1 ? 'it' : 'them'} first.';
  return 'Held by $by.$unlink';
}

/// Which of the person's categories are not in [space], for the Move
/// preview: by name, up to three.
@visibleForTesting
String missingCategoryNote(List<String> names, String space) {
  final distinct = names.toSet().toList();
  if (distinct.length == 1) {
    return 'Your category ${distinct.single} is not in $space';
  }
  if (distinct.length <= 3) {
    return 'Your categories '
        '${distinct.sublist(0, distinct.length - 1).join(', ')} and '
        '${distinct.last} are not in $space';
  }
  return '${distinct.length} of your categories are not in $space';
}

/// How far a change of owner not confirmed yet has got, on Account
/// ownership: "Moving 12 of 40 transactions".
@visibleForTesting
String movingNote(int done, int total) =>
    'Moving $done of $total ${total == 1 ? 'transaction' : 'transactions'}';
