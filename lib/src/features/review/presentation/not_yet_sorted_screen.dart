import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/work_calendar.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../activity/application/transaction_edit.dart';
import '../../payees/presentation/transaction_sheet.dart';
import '../../spaces/presentation/space_accounts_screen.dart';
import '../application/skip_providers.dart';
import 'skip_widgets.dart';
import 'sort_from_widgets.dart';

/// Unclassified transactions: spending with no category and money in with
/// no name, each with Skip and a swipe. A likely duplicate is never
/// skipped: it asks to keep both or remove one.
class NotYetSortedScreen extends ConsumerStatefulWidget {
  const NotYetSortedScreen({super.key});

  @override
  ConsumerState<NotYetSortedScreen> createState() => _NotYetSortedState();
}

class _NotYetSortedState extends ConsumerState<NotYetSortedScreen> {
  UnsortedKind? _only;

  /// The name of the row skipped last, to offer skipping the rest like it.
  String? _likeKey;

  /// Rows skipped here, gone at once while the list reads again: a row
  /// swiped away must leave the tree straight away.
  final _gone = <int>{};

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(unsortedItemsProvider);
    final cardPairs =
        ref.watch(unratedCardPairsProvider).value ?? const <UnratedCardPair>[];
    final all = [
      for (final i in async.value ?? const <UnsortedItem>[])
        if (!_gone.contains(i.entry.id)) i,
    ];
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final dupes = [
      for (final i in all)
        if (i.duplicateOf != null && i.entry.id < i.duplicateOf!) i,
    ];
    // The rows of an open "Same payment?" are asked about, not listed.
    final asked = {
      for (final p in cardPairs) ...[p.card.id, p.debit.id],
    };
    final listed = [
      for (final i in all)
        if (i.duplicateOf == null && !asked.contains(i.entry.id)) i,
    ];
    final rows = [
      for (final i in listed)
        if (_only == null || i.kind == _only) i,
    ];
    final like = _likeKey == null
        ? const <UnsortedItem>[]
        : [
            for (final i in all)
              if (i.duplicateOf == null &&
                  !asked.contains(i.entry.id) &&
                  i.likeKey == _likeKey)
                i,
          ];
    int count(UnsortedKind k) => listed.where((i) => i.kind == k).length;

    String detail(UnsortedItem i) => [
      shownMoney(context, i.entry.amountMinor, withCurrency: true) +
          (i.entry.isInflow ? ' in' : ''),
      dayHeading(i.entry.date, today: today),
      if (i.kind == UnsortedKind.noCategory) 'no category' else 'no name',
    ].join(' · ');

    ToSkip toSkip(UnsortedItem i) => (
      key: skippedTransactionKey(i.entry.id),
      title: i.name,
      detail: detail(i),
    );

    Future<void> skip(UnsortedItem i) async {
      setState(() {
        _likeKey = i.likeKey;
        _gone.add(i.entry.id);
      });
      await skipWithNote(context, ref, [toSkip(i)], said: 'Skipped ${i.name}.');
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Unclassified transactions'),
        actions: const [AmountsEye(), SizedBox(width: 8)],
      ),
      body: async.hasValue
          ? ListView(
              padding: Layout.screenList(context),
              children: [
                Text(
                  'Spending with no category and money in with no name.',
                  style: theme.textTheme.bodyLarge!.copyWith(
                    color: colors.textMuted,
                  ),
                ),
                const SizedBox(height: 12),
                const StartFromCard(),
                const NewAccountsAsk(),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final (kind, label) in [
                      // Owner decision (23 Dec 2026): All counts each
                      // open Ask first question once, with the rows.
                      (
                        null,
                        'All '
                            '${listed.length + dupes.length + cardPairs.length}',
                      ),
                      (
                        UnsortedKind.noCategory,
                        'No category ${count(UnsortedKind.noCategory)}',
                      ),
                      (
                        UnsortedKind.noName,
                        'No name ${count(UnsortedKind.noName)}',
                      ),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        selected: _only == kind,
                        showCheckmark: false,
                        onSelected: (_) => setState(() => _only = kind),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (like.length > 1)
                  Card(
                    key: const Key('skip-all-like'),
                    child: ListTile(
                      title: Text(
                        'Skip all ${like.length} from ${like.first.name}?',
                      ),
                      subtitle: const Text(
                        'They stay in totals and in Activity.',
                      ),
                      trailing: TextButton(
                        onPressed: () async {
                          final name = like.first.name;
                          setState(() {
                            _likeKey = null;
                            _gone.addAll([for (final i in like) i.entry.id]);
                          });
                          await skipWithNote(context, ref, [
                            for (final i in like) toSkip(i),
                          ], said: 'Skipped ${like.length} from $name.');
                        },
                        child: Text('Skip ${like.length}'),
                      ),
                    ),
                  ),
                if (dupes.isNotEmpty || cardPairs.isNotEmpty)
                  GroupedSection(
                    header: 'Ask first',
                    children: [
                      for (final p in cardPairs) _SamePaymentTile(p),
                      for (final d in dupes) _DuplicateTile(d),
                    ],
                  ),
                if (rows.isEmpty)
                  const EmptyNote('Nothing left to sort here.')
                else
                  GroupedSection(
                    footer:
                        'Swipe a row left to skip it. Tap a row to sort it. '
                        'Skipped rows stay in your totals.',
                    children: [
                      for (final i in rows)
                        SkipRow(
                          rowKey: ValueKey('unsorted-${i.entry.id}'),
                          title: Text(i.name),
                          subtitle: Text(detail(i)),
                          onTap: () =>
                              showTransactionSheet(context, i.entry.id),
                          onSkip: () => skip(i),
                        ),
                    ],
                  ),
              ],
            )
          : async.hasError
          ? ErrorView(
              'Unclassified transactions could not load.',
              onRetry: () => ref.invalidate(unsortedItemsProvider),
            )
          : const LoadingView(),
    );
  }
}

/// Two rows that look like one payment: never skipped. "Keep both" says
/// they are both real; "Remove one" deletes the later, to Recently
/// deleted.
class _DuplicateTile extends ConsumerWidget {
  const _DuplicateTile(this.item);

  final UnsortedItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final error = Theme.of(context).colorScheme.error;
    final e = item.entry;
    final other = item.duplicateOf!;
    final amount = shownMoney(context, e.amountMinor, withCurrency: true);
    return Column(
      key: Key('duplicate-${e.id}'),
      children: [
        ListTile(
          title: Text('Looks like a duplicate', style: TextStyle(color: error)),
          subtitle: Text(
            item.duplicateByCard
                ? 'A card payment in another currency and a debit close to '
                      'it on ${shortDate(e.date)} may be one payment. '
                      'Skipping would keep both in your totals.'
                : '$amount ${e.isInflow ? 'from' : 'to'} ${item.name} twice '
                      'on ${shortDate(e.date)}. Skipping would keep both in '
                      'your totals.',
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                key: Key('keep-both-${e.id}'),
                onPressed: () =>
                    ref.read(keptBothProvider.notifier).keepBoth(e.id, other),
                child: const Text('Keep both'),
              ),
              TextButton(
                key: Key('remove-one-${e.id}'),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final undo = await ref
                      .read(transactionEditorProvider)
                      .delete(other);
                  showNoteOn(
                    messenger,
                    'Removed one. It is in Deleted transactions.',
                    action: undo == null ? null : 'Undo',
                    onAction: undo,
                  );
                },
                child: const Text('Remove one'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Words of "Same payment?" (Phase 2, L-9).
abstract final class SamePaymentText {
  static const title = 'Same payment?';
  static const same = 'Same payment';
  static const two = 'Two payments';
  static const kept = 'One payment kept. The debit is in Deleted transactions.';

  static String noRate(String day) =>
      'No rate for $day, so the two amounts cannot be checked against each '
      'other.';

  static String note(String debit, String card) =>
      'Same payment: one payment of $debit, with $card kept on it. '
      'Two payments: both stay, and this is not asked again.';
}

/// A card payment in another currency and a debit near it on the same
/// account when no rate was kept for their day (Phase 2, L-9): "Same
/// payment" keeps one payment of the debit's amount with the card's kept
/// on it, the debit to Recently deleted; "Two payments" keeps both and is
/// not asked again.
class _SamePaymentTile extends ConsumerWidget {
  const _SamePaymentTile(this.pair);

  final UnratedCardPair pair;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final (:card, :debit) = pair;
    String money(LedgerEntry e) => shownMoney(
      context,
      e.amountMinor,
      currency: e.currency,
      withCurrency: true,
    );
    String when(LedgerEntry e) => [
      e.payeeName ?? e.counterpartyName ?? 'Card',
      '${shortDate(e.date)}, ${clockTime(e.occurredAt)}',
    ].join(' · ');
    return Column(
      key: Key('same-payment-${card.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          title: Text(
            SamePaymentText.title,
            style: TextStyle(color: theme.colorScheme.error),
          ),
          subtitle: Text(SamePaymentText.noRate(shortDate(card.date))),
        ),
        for (final e in [card, debit])
          ListTile(dense: true, title: Text(money(e)), subtitle: Text(when(e))),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: FilledButton(
                  key: Key('same-payment-yes-${card.id}'),
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final undo = await ref
                        .read(transactionEditorProvider)
                        .sameCardPayment(card.id, debit.id);
                    if (undo == null) return;
                    showNoteOn(
                      messenger,
                      SamePaymentText.kept,
                      action: 'Undo',
                      onAction: undo,
                    );
                  },
                  child: const Text(SamePaymentText.same),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  key: Key('same-payment-no-${card.id}'),
                  onPressed: () => ref
                      .read(keptBothProvider.notifier)
                      .keepBoth(card.id, debit.id),
                  child: const Text(SamePaymentText.two),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Text(
            SamePaymentText.note(money(debit), money(card)),
            style: theme.textTheme.bodySmall!.copyWith(color: colors.textMuted),
          ),
        ),
      ],
    );
  }
}
