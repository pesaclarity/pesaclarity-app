import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/transaction_edit.dart';
import 'transaction_actions.dart';

/// What Recently deleted says (decision 0036; Phase 1, screen 4, approved
/// as D-14).
abstract final class DeletedText {
  static const title = 'Recently deleted';

  /// Its row in Profile › Spaces, beside other recently deleted things.
  static const tile = 'Recently deleted transactions';
  static const kept = 'Kept for 30 days, then gone';
  static const intro =
      'Kept 30 days, then removed for good. Nothing here counts.';
  static const none = 'Transactions you delete show here for 30 days.';
  static const addedByHand = 'Added by hand';
  static const bothSides = 'Both sides';
  static const couldNotLoad = 'Recently deleted could not load.';

  static String daysLeft(int days) => switch (days) {
    0 => 'Goes today',
    1 => '1 day left',
    _ => '$days days left',
  };

  static String? conflict(Set<RestoreConflict> c) =>
      c.contains(RestoreConflict.accountGone)
      ? 'Its account is gone: it cannot come back'
      : c.contains(RestoreConflict.copyKept)
      ? 'A copy was imported since: restoring keeps one'
      : c.contains(RestoreConflict.transferTaken)
      ? 'Its other side is paired again: it comes back on its own'
      : null;

  static String restore(int n) => 'Restore $n';
  static String deleteNow(int n) => n == 0 ? 'Delete now' : 'Delete $n now';
  static String restored(int n, {required int notBack}) => [
    if (n > 0) '$n restored',
    if (notBack > 0) '$notBack could not come back: its account is gone',
  ].join('. ');
  static const deleteNowTitle = 'Delete these for good?';
  static const deleteAllTitle = 'Delete all of these for good?';
  static const deleteNowBody = 'They cannot be brought back afterwards.';
}

/// Profile › Spaces › Recently deleted: what the person deleted in the
/// open space, kept 30 days; one or several put back, links and all,
/// without counting twice. A conflict is flagged, not guessed (screen 4).
class RecentlyDeletedTransactionsScreen extends ConsumerStatefulWidget {
  const RecentlyDeletedTransactionsScreen({super.key});

  @override
  ConsumerState<RecentlyDeletedTransactionsScreen> createState() =>
      _RecentlyDeletedState();
}

class _RecentlyDeletedState
    extends ConsumerState<RecentlyDeletedTransactionsScreen> {
  final _chosen = <int>{};

  Future<void> _restore(List<DeletedRow> rows) async {
    final picked = [
      for (final r in rows)
        if (_chosen.contains(r.id)) r,
    ];
    if (picked.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    final editor = ref.read(transactionEditorProvider);
    final outcomes = await editor.restoreAll([
      for (final r in picked) ...r.ids,
    ]);
    final back = [
      for (final r in picked)
        if (outcomes[r.id]?.restored ?? false) r,
    ];
    if (!mounted) return;
    setState(_chosen.clear);
    showNoteOn(
      messenger,
      DeletedText.restored(back.length, notBack: picked.length - back.length),
      action: back.isEmpty ? null : TransactionEditText.undo,
      actionFor: undoNoteDuration,
      // Undo deletes them again, both sides of an own move together.
      onAction: back.isEmpty
          ? null
          : () async {
              for (final r in back) {
                try {
                  await editor.delete(
                    r.id,
                    reason: r.reason,
                    otherSide: r.otherSide != null,
                  );
                } on DeleteRefused {
                  // Linked since it came back: it stays (D-13).
                }
              }
            },
    );
  }

  Future<void> _deleteNow(List<DeletedRow> rows) async {
    final all = _chosen.isEmpty;
    final yes = await confirmDelete(
      context,
      title: all ? DeletedText.deleteAllTitle : DeletedText.deleteNowTitle,
      body: DeletedText.deleteNowBody,
    );
    if (!yes) return;
    await ref.read(transactionEditorProvider).forget([
      for (final r in rows)
        if (all || _chosen.contains(r.id)) ...r.ids,
    ]);
    if (mounted) setState(_chosen.clear);
  }

  @override
  Widget build(BuildContext context) {
    final kept = ref.watch(recentlyDeletedProvider);
    final today = ref.watch(clockProvider)();
    final theme = Theme.of(context);
    final muted = PesaColors.of(context).textMuted;
    final rows = kept.value ?? const <DeletedRow>[];
    _chosen.retainAll({for (final r in rows) r.id});
    return Scaffold(
      appBar: AppBar(title: const Text(DeletedText.title)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          Layout.gutter,
          8,
          Layout.gutter,
          Layout.listEnd(context),
        ),
        children: [
          Text(
            DeletedText.intro,
            style: theme.textTheme.bodyLarge!.copyWith(color: muted),
          ),
          const SizedBox(height: 16),
          switch (kept) {
            AsyncData(value: final rows) when rows.isEmpty => const EmptyNote(
              DeletedText.none,
            ),
            AsyncData(value: final rows) => GroupedSection(
              children: [
                for (final r in rows)
                  CheckboxListTile(
                    key: Key('deleted-${r.id}'),
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _chosen.contains(r.id),
                    onChanged: (on) => setState(
                      () => on! ? _chosen.add(r.id) : _chosen.remove(r.id),
                    ),
                    title: Text(r.name ?? DeletedText.addedByHand),
                    subtitle: Text(
                      [
                        DeletedText.daysLeft(r.daysLeft(today)),
                        if (r.otherSide != null) DeletedText.bothSides,
                        ?DeletedText.conflict(r.conflicts),
                        if (r.reason != null) 'Why: ${r.reason}',
                      ].join(' · '),
                    ),
                    secondary: Text(
                      shownMoney(
                        context,
                        r.outflow ? -r.amountMinor : r.amountMinor,
                        currency: r.currency,
                      ),
                    ),
                  ),
              ],
            ),
            AsyncError() => ErrorView(
              DeletedText.couldNotLoad,
              onRetry: () => ref.invalidate(recentlyDeletedProvider),
            ),
            _ => const LoadingView(inList: true),
          },
          if (rows.isNotEmpty) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    key: const Key('deleted-restore'),
                    onPressed: _chosen.isEmpty ? null : () => _restore(rows),
                    child: Text(DeletedText.restore(_chosen.length)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    key: const Key('deleted-delete-now'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                    onPressed: () => _deleteNow(rows),
                    child: Text(DeletedText.deleteNow(_chosen.length)),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
