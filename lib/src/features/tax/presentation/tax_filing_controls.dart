import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/time/clock.dart';
import '../../../domain/plan/plan_payment.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/marks.dart';
import '../../../theme/pesa_colors.dart';
import '../../documents/presentation/proof_file_field.dart';
import '../application/tax_filing_actions.dart';
import '../application/tax_obligations_providers.dart';
import '../application/tax_providers.dart';

/// What mockup 09 D and E say.
abstract final class TaxFilingText {
  static const markFiled = 'Mark filed';
  static String title(String what) => 'Mark $what filed';
  static const filedOn = 'Filed on';
  static const ack = 'KRA acknowledgement number (optional)';
  static const ackHint = 'e.g. KRA2026…';
  static const proof = 'Proof (optional)';
  static const what =
      'What this does: records that you filed. It does not pay the '
      'obligation or change any amount. You can undo it; the undo is kept '
      'in the history.';
  static const cancel = 'Cancel';
  static const filed = 'Filed';
  static const marked = 'Marked filed.';
  static const undo = 'Undo';
  static String noneKept(int year) => 'No instalments kept for $year yet.';
  static const createButton = 'Create instalments';
  static String createTitle(int year) => 'Create $year instalments';
  static String from(String money, String pack) =>
      'From your estimate of $money with tax pack $pack. Equal shares; the '
      'last takes the remainder.';
  static const dates =
      'Instalment dates: 20th of the 4th, 6th, 9th and 12th month';
  static const verify = 'Verify';
  static const neverChange =
      'Kept amounts never change when the estimate or the pack changes; a '
      'new pack offers an explicit amendment with a reason.';
  static String create(int n) => 'Create $n instalments';
}

/// "Mark filed" or "Filed" beside an obligation (mockup 09 B, D).
class FiledControl extends ConsumerWidget {
  const FiledControl({required this.obligation, required this.name, super.key});

  final ObligationRow obligation;

  /// Such as `Turnover Tax 2026-11`.
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Not for people with tax turned off (owner, 2026-12-15).
    if (!ref.watch(taxAppliesProvider)) return const SizedBox.shrink();
    final o = obligation;
    if (o.filed) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          const Tag(TaxFilingText.filed, tone: Tone.success),
          TextButton(
            key: Key('tax-undo-filed-${o.id}'),
            onPressed: () => ref.read(taxFilingActionsProvider).undoFiled(o.id),
            child: Semantics(
              label: '${TaxFilingText.undo} filed for $name',
              excludeSemantics: true,
              child: const Text(TaxFilingText.undo),
            ),
          ),
        ],
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: OutlinedButton(
        key: Key('tax-mark-filed-${o.id}'),
        onPressed: () => showAppSheet<void>(
          context: context,
          builder: (context) => _MarkFiledSheet(obligation: o, name: name),
        ),
        child: Semantics(
          label: '${TaxFilingText.markFiled}: $name',
          excludeSemantics: true,
          child: const Text(TaxFilingText.markFiled),
        ),
      ),
    );
  }
}

class _MarkFiledSheet extends ConsumerStatefulWidget {
  const _MarkFiledSheet({required this.obligation, required this.name});

  final ObligationRow obligation;
  final String name;

  @override
  ConsumerState<_MarkFiledSheet> createState() => _MarkFiledSheetState();
}

class _MarkFiledSheetState extends ConsumerState<_MarkFiledSheet> {
  final _ack = TextEditingController();
  CalendarDate? _on;
  ProofFile? _proof;
  bool _saving = false;

  @override
  void dispose() {
    _ack.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final on = _on ?? today;
    return SheetBody(
      title: TaxFilingText.title(widget.name),
      children: [
        DateField(
          key: const Key('tax-filed-on'),
          label: TaxFilingText.filedOn,
          value: on,
          firstDate: CalendarDate(2000, 1, 1),
          lastDate: today,
          onChanged: (d) => setState(() => _on = d),
        ),
        const SizedBox(height: 16),
        LabeledField(
          label: TaxFilingText.ack,
          child: TextField(
            key: const Key('tax-filed-ack'),
            controller: _ack,
            decoration: const InputDecoration(hintText: TaxFilingText.ackHint),
          ),
        ),
        const SizedBox(height: 16),
        Text(TaxFilingText.proof, style: TextStyle(color: colors.textMuted)),
        const SizedBox(height: 8),
        ProofFileField(
          key: const Key('tax-filed-proof'),
          keyPrefix: 'tax-filed-proof',
          file: _proof,
          onChanged: (f) => setState(() => _proof = f),
        ),
        const SizedBox(height: 16),
        Text(TaxFilingText.what, style: TextStyle(color: colors.textMuted)),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('tax-filed-save'),
          onPressed: _saving
              ? null
              : () async {
                  setState(() => _saving = true);
                  final navigator = Navigator.of(context);
                  final actions = ref.read(taxFilingActionsProvider);
                  await actions.markFiled(
                    widget.obligation.id,
                    on,
                    acknowledgement: _ack.text,
                    proof: _proof,
                  );
                  navigator.pop();
                },
          child: const Text(TaxFilingText.markFiled),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(TaxFilingText.cancel),
        ),
      ],
    );
  }
}

/// "No instalments kept for … yet" with Create instalments (mockup 09 B),
/// shown only when there is something to offer.
class InstalmentOfferCard extends ConsumerWidget {
  const InstalmentOfferCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offer = ref.watch(instalmentOfferProvider).value;
    if (offer == null || !ref.watch(taxAppliesProvider)) {
      return const SizedBox.shrink();
    }
    return Card(
      key: const Key('tax-instalment-offer'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(TaxFilingText.noneKept(offer.year)),
            const SizedBox(height: 12),
            OutlinedButton(
              key: const Key('tax-create-instalments'),
              onPressed: () => showAppSheet<void>(
                context: context,
                builder: (context) => _CreateInstalmentsSheet(offer: offer),
              ),
              child: const Text(TaxFilingText.createButton),
            ),
          ],
        ),
      ),
    );
  }
}

class _CreateInstalmentsSheet extends ConsumerStatefulWidget {
  const _CreateInstalmentsSheet({required this.offer});

  final InstalmentOffer offer;

  @override
  ConsumerState<_CreateInstalmentsSheet> createState() =>
      _CreateInstalmentsSheetState();
}

class _CreateInstalmentsSheetState
    extends ConsumerState<_CreateInstalmentsSheet> {
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final o = widget.offer;
    String money(int minor) =>
        '${BaseCurrency.code} ${shownMoney(context, minor, withCurrency: false)}';
    return SheetBody(
      title: TaxFilingText.createTitle(o.year),
      children: [
        Text(
          TaxFilingText.from(money(o.estimateMinor), o.packVersion),
          style: TextStyle(color: colors.textMuted),
        ),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              for (final i in o.instalments)
                ListTile(
                  key: Key('tax-instalment-${i.period}'),
                  title: Text(dateLabel(i.dueOn)),
                  trailing: Text(money(i.amountMinor)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                TaxFilingText.dates,
                style: TextStyle(color: colors.textMuted),
              ),
            ),
            const SizedBox(width: 8),
            const Tag(TaxFilingText.verify, tone: Tone.warning),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          TaxFilingText.neverChange,
          style: TextStyle(color: colors.textMuted),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('tax-instalments-save'),
          onPressed: _saving
              ? null
              : () async {
                  setState(() => _saving = true);
                  final navigator = Navigator.of(context);
                  await ref.read(taxFilingActionsProvider).createInstalments(o);
                  navigator.pop();
                },
          child: Text(TaxFilingText.create(o.instalments.length)),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(TaxFilingText.cancel),
        ),
      ],
    );
  }
}
