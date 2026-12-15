import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../domain/time/date_formats.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../theme/pesa_colors.dart';
import '../application/tax_obligations_providers.dart';
import '../application/tax_providers.dart';

/// What mockup 25 says.
abstract final class TaxAmendText {
  static const amend = 'Amend';
  static String title(String what) => 'Amend $what';
  static const amount = 'Amount';
  static const reason = 'Reason (required)';
  static const needReason = 'Add a reason so the history explains this change.';
  static const amendedReturn = 'Amended return (required, already filed)';
  static const needReturn = 'Name the amended return you filed.';
  static const notFiled = 'Not filed yet, so no amended return is needed.';
  static const original =
      'The original stays in the history below. Nothing is overwritten.';
  static const save = 'Save amendment';
  static const cancel = 'Cancel';
  static String changes(int n) => 'Changes · $n';
  static String fromTo(String from, String to) => 'From $from to $to';
  static String who(String by, String on, String reason) =>
      '$by · $on · "$reason"';
  static const returnName = 'Amended return:';
}

/// "Amend" and the "Changes" list under an obligation (mockup 25 A).
class AmendmentControl extends ConsumerWidget {
  const AmendmentControl({
    required this.obligation,
    required this.name,
    super.key,
  });

  final ObligationRow obligation;

  /// Such as `Income tax 2025`.
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(taxAppliesProvider)) return const SizedBox.shrink();
    final o = obligation;
    final colors = PesaColors.of(context);
    String money(int minor) =>
        '${BaseCurrency.code} ${shownMoney(context, minor, withCurrency: false)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: OutlinedButton(
            key: Key('tax-amend-${o.id}'),
            onPressed: () => showAppSheet<void>(
              context: context,
              builder: (context) => AmendSheet(obligation: o, name: name),
            ),
            child: Semantics(
              label: '${TaxAmendText.amend} $name',
              excludeSemantics: true,
              child: const Text(TaxAmendText.amend),
            ),
          ),
        ),
        if (o.changes.isNotEmpty)
          Card(
            key: Key('tax-changes-${o.id}'),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    TaxAmendText.changes(o.changes.length).toUpperCase(),
                    style: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(color: colors.textMuted),
                  ),
                  for (final (i, c) in o.changes.indexed) ...[
                    if (i > 0) const Divider(height: 24),
                    const SizedBox(height: 8),
                    Text(
                      TaxAmendText.fromTo(money(c.fromMinor), money(c.toMinor)),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      TaxAmendText.who(
                        c.by,
                        '${shortDate(c.on)} ${c.on.year}',
                        c.reason,
                      ),
                      style: TextStyle(color: colors.textMuted),
                    ),
                    if (c.amendedReturn case final r?)
                      Text(
                        '${TaxAmendText.returnName}\n$r',
                        style: TextStyle(color: colors.textMuted),
                      ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// The amend sheet (mockup 25 B, C): a reason always, and the amended
/// return when the obligation was filed; save stays off until both are
/// given.
class AmendSheet extends ConsumerStatefulWidget {
  const AmendSheet({required this.obligation, required this.name, super.key});

  final ObligationRow obligation;
  final String name;

  @override
  ConsumerState<AmendSheet> createState() => _AmendSheetState();
}

class _AmendSheetState extends ConsumerState<AmendSheet> {
  late final _amount = TextEditingController(
    text: (widget.obligation.amountMinor / 100).toStringAsFixed(2),
  );
  final _reason = TextEditingController();
  final _return = TextEditingController();
  bool _touched = false;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    _return.dispose();
    super.dispose();
  }

  int? get _minor => _amount.text.trim().isEmpty
      ? null
      : AmountField.amountFrom(_amount.text, currency: BaseCurrency.code);

  bool get _ready =>
      _minor != null &&
      _reason.text.trim().isNotEmpty &&
      (!widget.obligation.filed || _return.text.trim().isNotEmpty);

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final filed = widget.obligation.filed;
    final missingReason = _touched && _reason.text.trim().isEmpty;
    return SheetBody(
      title: TaxAmendText.title(widget.name),
      children: [
        AmountField(
          key: const Key('tax-amend-amount'),
          controller: _amount,
          label: TaxAmendText.amount,
          currency: BaseCurrency.code,
          allowZero: true,
          requireAmount: true,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        LabeledField(
          label: TaxAmendText.reason,
          child: TextField(
            key: const Key('tax-amend-reason'),
            controller: _reason,
            onChanged: (_) => setState(() => _touched = true),
            decoration: InputDecoration(
              errorText: missingReason ? TaxAmendText.needReason : null,
              errorMaxLines: 3,
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (filed)
          LabeledField(
            label: TaxAmendText.amendedReturn,
            child: TextField(
              key: const Key('tax-amend-return'),
              controller: _return,
              onChanged: (_) => setState(() {}),
            ),
          )
        else
          Text(
            TaxAmendText.notFiled,
            style: TextStyle(color: colors.textMuted),
          ),
        const SizedBox(height: 16),
        Text(TaxAmendText.original, style: TextStyle(color: colors.textMuted)),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('tax-amend-save'),
          onPressed: !_ready || _saving
              ? null
              : () async {
                  setState(() => _saving = true);
                  final navigator = Navigator.of(context);
                  await ref
                      .read(obligationActionsProvider)
                      .amend(
                        widget.obligation.id,
                        amountMinor: _minor!,
                        reason: _reason.text,
                        amendedReturn: filed ? _return.text : null,
                      );
                  navigator.pop();
                },
          child: const Text(TaxAmendText.save),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(TaxAmendText.cancel),
        ),
      ],
    );
  }
}
