import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/selector_field.dart';
import '../../../theme/pesa_colors.dart';
import '../../accounts/application/my_accounts_providers.dart';
import '../../insights/application/insights_providers.dart';
import '../../payees/presentation/category_picker.dart';
import '../application/transaction_edit.dart';
import 'delete_impact_sheet.dart';

/// What the sheet for correcting a row read from a message or a statement
/// says (Phase 1, screen 5; mockup approved as D-14).
abstract final class CorrectRowText {
  static const open = 'Correct';
  static const title = 'Transaction';
  static const asRead = 'From the message (kept as it was)';
  static const asReadStatement = 'From the statement (kept as it was)';
  static const thisIs = 'This is';
  static const moneyOut = 'Money out';
  static const ownMove = 'Own move';
  static const moneyIn = 'Money in';
  static const notTransaction = notTransactionReason;
  static const notTransactionNote =
      'It leaves your totals and waits in Deleted transactions for 30 days. '
      'The message stays; its balance is kept as evidence.';
  static const marked = 'Marked not a transaction.';
  static const category = 'Category';
  static const noCategory = 'Predicted';
  static const toAccount = 'To account';
  static const fromAccount = 'From account';
  static const chooseAccount = 'Choose';
  static const note =
      'Your change is kept apart from the message. The message itself '
      'stays.';
  static const save = 'Save';
  static const saved = 'Corrected.';

  /// "Paid Ksh 1,200.00 to JAVA HOUSE · Ref TLE8ABC34".
  static String said(AsRead r, String money) => [
    '${r.outflow ? 'Paid' : 'Received'} $money'
        '${r.name == null ? '' : ' ${r.outflow ? 'to' : 'from'} ${r.name}'}',
    if (r.receiptNo case final ref?) 'Ref $ref',
  ].join(' · ');
}

/// What the sheet's "This is" offers: the row's type, or not a
/// transaction at all (D-11).
enum _ThisIs { moneyOut, ownMove, moneyIn, notTransaction }

/// Opens the correction sheet for row [id]. Returns what brings the row
/// back when it was marked not a transaction, so the caller can close
/// over it and offer Undo; null otherwise.
Future<Future<bool> Function()?> showCorrectRowSheet(
  BuildContext context, {
  required int id,
  required int accountId,
  required bool statement,
}) => showAppSheet<Future<bool> Function()>(
  context: context,
  builder: (_) =>
      CorrectRowSheet(id: id, accountId: accountId, statement: statement),
);

class CorrectRowSheet extends ConsumerStatefulWidget {
  const CorrectRowSheet({
    required this.id,
    required this.accountId,
    required this.statement,
    super.key,
  });

  final int id;
  final int accountId;
  final bool statement;

  @override
  ConsumerState<CorrectRowSheet> createState() => _CorrectRowSheetState();
}

class _CorrectRowSheetState extends ConsumerState<CorrectRowSheet> {
  _ThisIs? _type;
  DeleteHold? _held;
  int? _categoryId;
  int? _otherAccountId;
  var _started = false;
  var _saving = false;

  void _start(AsRead r, bool outflowNow) {
    if (_started) return;
    _started = true;
    _type = r.transferAccountId != null
        ? _ThisIs.ownMove
        : outflowNow
        ? _ThisIs.moneyOut
        : _ThisIs.moneyIn;
    _categoryId = r.categoryId;
    _otherAccountId = r.transferAccountId;
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    final editor = ref.read(transactionEditorProvider);
    if (_type == _ThisIs.notTransaction) {
      try {
        final undo = await editor.notATransaction(widget.id);
        if (!mounted) return;
        navigator.pop(undo);
      } on DeleteRefused catch (refused) {
        if (mounted) {
          setState(() {
            _held = refused.hold;
            _saving = false;
          });
        }
      }
      return;
    }
    final type = switch (_type!) {
      _ThisIs.ownMove => RowType.ownMove,
      _ThisIs.moneyIn => RowType.moneyIn,
      _ => RowType.moneyOut,
    };
    final ok = await ref
        .read(transactionEditorProvider)
        .correct(
          widget.id,
          RowCorrection(
            type,
            otherAccountId: _otherAccountId,
            categoryId: _categoryId,
          ),
        );
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final r = ref.watch(asReadProvider(widget.id)).value;
    final changes = ref.watch(rowOriginProvider(widget.id)).value;
    if (r == null || changes == null) return const SizedBox.shrink();
    _start(r, r.outflowNow);
    final theme = Theme.of(context);
    final muted = PesaColors.of(context).textMuted;
    final accounts = ref.watch(accountInfosProvider).value ?? const {};
    final names = ref.watch(categoryNamesProvider).value ?? const {};
    final others = [
      for (final a in accounts.values)
        if (a.id != widget.accountId && !a.hidden) a,
    ];
    final own = _type == _ThisIs.ownMove;
    final notTransaction = _type == _ThisIs.notTransaction;
    final money = shownMoney(context, r.amountMinor, currency: r.currency);
    return SheetBody(
      title: CorrectRowText.title,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: theme.dividerColor),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.statement
                      ? CorrectRowText.asReadStatement
                      : CorrectRowText.asRead,
                  style: theme.textTheme.bodySmall!.copyWith(color: muted),
                ),
                const SizedBox(height: 4),
                Text(
                  CorrectRowText.said(r, money),
                  key: const Key('correct-as-read'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(CorrectRowText.thisIs, style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        ChoiceMenu<_ThisIs>(
          key: const Key('correct-type'),
          name: CorrectRowText.thisIs,
          expand: true,
          options: const [
            (_ThisIs.moneyOut, CorrectRowText.moneyOut),
            (_ThisIs.ownMove, CorrectRowText.ownMove),
            (_ThisIs.moneyIn, CorrectRowText.moneyIn),
            (_ThisIs.notTransaction, CorrectRowText.notTransaction),
          ],
          value: _type!,
          onChanged: (t) => setState(() {
            _type = t;
            _held = null;
          }),
        ),
        const SizedBox(height: 16),
        if (notTransaction) ...[
          if (_held case final hold?) ...[
            Text(
              DeleteImpactText.held(hold),
              key: const Key('correct-held'),
              style: theme.textTheme.bodyMedium!.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              DeleteImpactText.heldNote(hold.by),
              style: theme.textTheme.bodySmall!.copyWith(color: muted),
            ),
            const SizedBox(height: 12),
          ],
        ] else if (own)
          SelectorField(
            key: const Key('correct-account'),
            label: r.outflow
                ? CorrectRowText.toAccount
                : CorrectRowText.fromAccount,
            value:
                accounts[_otherAccountId]?.name ?? CorrectRowText.chooseAccount,
            onTap: () async {
              final chosen = await showOptionSheet<int>(
                context,
                title: r.outflow
                    ? CorrectRowText.toAccount
                    : CorrectRowText.fromAccount,
                options: [for (final a in others) (a.id, a.name)],
                selected: _otherAccountId,
              );
              if (chosen != null) setState(() => _otherAccountId = chosen);
            },
          )
        else
          SelectorField(
            key: const Key('correct-category'),
            label: CorrectRowText.category,
            value: names[_categoryId] ?? CorrectRowText.noCategory,
            onTap: () async {
              final choice = await pickCategory(
                context,
                selectedId: _categoryId,
              );
              if (choice is ChosenCategory) {
                setState(() => _categoryId = choice.id);
              }
            },
          ),
        const SizedBox(height: 12),
        Text(
          notTransaction
              ? CorrectRowText.notTransactionNote
              : CorrectRowText.note,
          style: theme.textTheme.bodySmall!.copyWith(color: muted),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('correct-save'),
          onPressed:
              _saving ||
                  (own && _otherAccountId == null) ||
                  (notTransaction && _held != null)
              ? null
              : _save,
          child: const Text(CorrectRowText.save),
        ),
      ],
    );
  }
}
