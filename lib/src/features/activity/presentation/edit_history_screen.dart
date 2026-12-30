import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/enums.dart';
import '../../../domain/ledger/edit_history.dart';
import '../../../domain/ledger/ledger_labels.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/work_calendar.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/transaction_edit.dart';

/// Words of the edit history (Phase 2, L-10).
abstract final class EditHistoryText {
  static const title = 'Edit history';
  static const open = 'Edit history';
  static const restore = 'Restore earlier value';
  static const restored = 'Earlier value restored.';
  static const undone = 'Undone';
  static const added = 'Added';
  static const notKept = 'What it changed was not kept.';
  static const footer =
      'Restoring adds an edit. Nothing in this list is removed.';

  static String from(TransactionSource source) => switch (source) {
    TransactionSource.sms => 'From the message',
    TransactionSource.statement => 'From the statement',
    TransactionSource.manual => 'Typed in',
  };

  static String who(String by) => by == 'person' ? 'You' : 'The app';

  static String? where(String source) => switch (source) {
    'correction' => 'Correct',
    'same_payment' => 'Same payment',
    'history' => 'Restore',
    _ => null,
  };

  static String field(EditField field) => switch (field) {
    EditField.amount => 'Amount',
    EditField.date => 'Date',
    EditField.account => 'Account',
    EditField.direction => 'Money in or out',
    EditField.name => 'Name',
    EditField.category => 'Category',
    EditField.type => 'Type',
    EditField.rate => 'Rate',
  };
}

/// Every edit of transaction [id], newest first, undone ones too, with
/// what each changed (Phase 2, L-10). An edit not undone can be restored:
/// that adds an edit; nothing here is removed.
class EditHistoryScreen extends ConsumerWidget {
  const EditHistoryScreen({required this.id, super.key});

  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(editHistoryProvider(id));
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final view = async.value;
    return Scaffold(
      appBar: AppBar(
        title: const Text(EditHistoryText.title),
        actions: const [AmountsEye(), SizedBox(width: 8)],
      ),
      body: view != null
          ? ListView(
              padding: Layout.screenList(context),
              children: [
                Text(
                  '${view.now.name ?? 'No name'} · '
                  '${shownMoney(context, view.now.amountMinor, currency: view.now.currency, withCurrency: true)}',
                  key: const Key('edit-history-header'),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Card(
                  child: Column(
                    children: [
                      for (final step in view.steps) ...[
                        _StepTile(id: id, step: step, view: view),
                        const Divider(height: 1),
                      ],
                      ListTile(
                        key: const Key('edit-history-added'),
                        title: const Text(EditHistoryText.added),
                        subtitle: Text(EditHistoryText.from(view.source)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  EditHistoryText.footer,
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ],
            )
          : async.hasError
          ? ErrorView(
              'Edit history could not load.',
              onRetry: () => ref.invalidate(editHistoryProvider(id)),
            )
          : async.isLoading
          ? const LoadingView()
          : const EmptyNote('This transaction is gone.'),
    );
  }
}

class _StepTile extends ConsumerWidget {
  const _StepTile({required this.id, required this.step, required this.view});

  final int id;
  final EditStep step;
  final EditHistoryView view;

  String _value(
    BuildContext context,
    EditField field,
    EditSnapshot s,
  ) => switch (field) {
    EditField.amount => shownMoney(
      context,
      s.amountMinor,
      currency: s.currency,
      withCurrency: true,
    ),
    EditField.date =>
      '${shortDate(CalendarDate.local(s.occurredAt))}, '
          '${clockTime(s.occurredAt)}',
    EditField.account => view.accountNames[s.accountId] ?? 'An account removed',
    EditField.direction =>
      s.direction == TransactionDirection.outflow ? 'Money out' : 'Money in',
    EditField.name => s.name ?? 'No name',
    EditField.category =>
      s.categoryId == null
          ? 'Not chosen'
          : view.categoryNames[s.categoryId] ?? 'A category removed',
    EditField.type => s.kind == null ? 'Not set' : kindLabel(s.kind!),
    EditField.rate => s.rateMicros == null ? 'No rate' : 'Rate kept',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final muted = theme.textTheme.bodySmall!.copyWith(color: colors.textMuted);
    final where = EditHistoryText.where(step.source);
    final heading = [
      '${shortDate(CalendarDate.local(step.at))}, ${clockTime(step.at)}',
      EditHistoryText.who(step.by),
      ?where,
    ].join(' · ');
    return Padding(
      key: Key('edit-step-${step.versionId}'),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(heading, style: muted)),
              if (step.undone)
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: colors.border),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    child: Text(EditHistoryText.undone, style: muted),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          if (step.after == null)
            Text(EditHistoryText.notKept, style: theme.textTheme.bodyMedium)
          else
            for (final field in step.fields)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${EditHistoryText.field(field)}: ',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(
                        text: _value(context, field, step.before),
                        style: const TextStyle(
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                      TextSpan(
                        text: ' → ${_value(context, field, step.after!)}',
                      ),
                    ],
                  ),
                  style: theme.textTheme.bodyMedium,
                ),
              ),
          if (step.canRestore)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: Key('edit-restore-${step.versionId}'),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  if (await ref
                      .read(transactionEditorProvider)
                      .restoreEarlier(id, step)) {
                    showNoteOn(messenger, EditHistoryText.restored);
                  }
                },
                child: const Text(EditHistoryText.restore),
              ),
            ),
        ],
      ),
    );
  }
}
