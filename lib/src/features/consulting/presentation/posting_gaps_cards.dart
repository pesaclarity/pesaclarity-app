import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../application/posting_gaps.dart';

/// What mockup 23 says.
abstract final class GapText {
  static String notYet(int n) => 'Not in the Books yet · $n';
  static const notYetWhy =
      'These are left out until you give what is missing. Totals leave them '
      'out; nothing is guessed.';
  static String toResolve(int n) => 'To resolve · $n';
  static String leavesOut(int n) =>
      'Figures here leave out $n item${n == 1 ? '' : 's'} above';
  static const partial = 'Partial';
  static const invoiceTitle = 'Books need one thing';
  static const withholdingWhy =
      'The withholding is still owed in the Books: it needs the KES amount '
      'on the certificate, from the KRA certificate, not worked out by the '
      'app.';
  static const thirdWhy =
      'This payment came in a third currency: the Books need the rate you '
      'confirm to KES before they post it.';
  static const reviewTitle = 'Recoverable difference';
  static const paid = 'Paid';
  static const recovered = 'Recovered';
  static const difference = 'Difference';
  static const reviewWhy =
      'The app does not call this FX or income. It stays on Recoverable '
      'from clients until you choose; any choice is a dated entry with your '
      'reason, and can be undone.';
  static const ask = 'Ask my accountant (copy details)';
  static const leave = 'Leave it for now';
  static const decision = 'Needs a decision';
  static const decisionWhy =
      'Posting it as FX or as a charge is not offered until the owner '
      'approves a policy (doc 18 §8, policy 3).';
  static const copied = 'Details copied.';
  static const certificate = 'KES on the certificate';
  static const certificateHint =
      'From the KRA certificate, not worked out by the app.';
  static const save = 'Save amount';
  static const needAmount = 'Enter the amount on the certificate';
  static const saved = 'Certificate amount saved. The Books post it now.';
}

String _kes(int minor) => formatMoney(
  Money(minor, currency: BaseCurrency.code),
  alwaysShowMinorUnits: true,
);

/// Opens the place to give what gap [g] is missing, or its review.
void openGap(BuildContext context, GapItem g) {
  switch (g.kind) {
    case GapKind.withholding || GapKind.thirdCurrency when g.invoiceId != null:
      context.push(AppRoutes.consultingInvoice(g.invoiceId!));
    case GapKind.credit when g.clientId != null:
      context.push(AppRoutes.consultingClient(g.clientId!));
    case GapKind.difference:
      showAppSheet<void>(
        context: context,
        builder: (context) => _ReviewSheet(item: g),
      );
    case _:
      context.push(AppRoutes.consultingExpenses);
  }
}

/// "Not in the Books yet" and "To resolve" (mockup 23 A), shown only when
/// the consulting Books leave something out.
class BooksGapsSection extends ConsumerWidget {
  const BooksGapsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gaps = ref.watch(postingGapsProvider).value ?? const [];
    if (gaps.isEmpty) return const SizedBox.shrink();
    final colors = PesaColors.of(context);
    final missing = [
      for (final g in gaps)
        if (g.kind != GapKind.difference) g,
    ];
    final resolve = [
      for (final g in gaps)
        if (g.kind == GapKind.difference) g,
    ];
    Widget row(GapItem g, int i) => ListTile(
      key: Key('books-gap-$i'),
      title: Text(g.title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            g.kind == GapKind.difference
                ? '${g.detail}: paid ${_kes(g.paidMinor ?? 0)}, recovered '
                      '${_kes(g.recoveredMinor ?? 0)}. The '
                      '${_kes(g.differenceMinor.abs())} stays here until you '
                      'decide.'
                : g.detail,
          ),
          const SizedBox(height: 4),
          OutlinedButton(
            key: Key('books-gap-$i-action'),
            onPressed: () => openGap(context, g),
            child: Semantics(
              label: '${g.kind.action}: ${g.title}',
              excludeSemantics: true,
              child: Text(g.kind.action),
            ),
          ),
        ],
      ),
    );
    var i = 0;
    return Column(
      key: const Key('books-gaps'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (missing.isNotEmpty)
          Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Text(
                    GapText.notYet(missing.length).toUpperCase(),
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text(
                    GapText.notYetWhy,
                    style: TextStyle(color: colors.textMuted),
                  ),
                ),
                for (final g in missing) row(g, i++),
              ],
            ),
          ),
        if (resolve.isNotEmpty)
          Card(
            key: const Key('books-to-resolve'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Text(
                    GapText.toResolve(resolve.length).toUpperCase(),
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                ),
                for (final g in resolve) row(g, i++),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(child: Text(GapText.leavesOut(missing.length))),
              const SizedBox(width: 8),
              const Tag(GapText.partial, tone: Tone.warning),
            ],
          ),
        ),
      ],
    );
  }
}

/// "Books need one thing" on an affected invoice (mockup 23 B).
class InvoiceGapsCard extends ConsumerWidget {
  const InvoiceGapsCard({required this.invoiceId, super.key});

  final int invoiceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gaps = ref.watch(invoiceGapsProvider(invoiceId)).value ?? const [];
    if (gaps.isEmpty) return const SizedBox.shrink();
    return Card(
      key: const Key('invoice-gaps'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              GapText.invoiceTitle.toUpperCase(),
              style: Theme.of(context).textTheme.labelMedium,
            ),
            for (final g in gaps) ...[
              const SizedBox(height: 8),
              Text(
                g.kind == GapKind.withholding
                    ? GapText.withholdingWhy
                    : GapText.thirdWhy,
              ),
              if (g.kind == GapKind.withholding && g.paymentId != null)
                CertificateAmountForm(paymentId: g.paymentId!),
            ],
          ],
        ),
      ),
    );
  }
}

/// The KES amount on the withholding certificate (mockup 23 B), as
/// documented: never worked out by the app.
class CertificateAmountForm extends ConsumerStatefulWidget {
  const CertificateAmountForm({required this.paymentId, super.key});

  final int paymentId;

  @override
  ConsumerState<CertificateAmountForm> createState() =>
      _CertificateAmountFormState();
}

class _CertificateAmountFormState extends ConsumerState<CertificateAmountForm> {
  final _amount = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final minor = AmountField.amountFrom(
      _amount.text,
      currency: BaseCurrency.code,
    )!;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    await saveCertificateAmount(ref, widget.paymentId, minor);
    if (mounted) setState(() => _saving = false);
    messenger?.showSnackBar(const SnackBar(content: Text(GapText.saved)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 12),
          AmountField(
            key: Key('certificate-amount-${widget.paymentId}'),
            controller: _amount,
            label: GapText.certificate,
            currency: BaseCurrency.code,
          ),
          const SizedBox(height: 8),
          Text(
            GapText.certificateHint,
            style: TextStyle(color: colors.textMuted),
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: Key('certificate-save-${widget.paymentId}'),
            onPressed: _saving ? null : _save,
            child: const Text(GapText.save),
          ),
        ],
      ),
    );
  }
}

/// The paid-versus-recovered difference (mockup 23 C): review only, no
/// posting action until a policy is approved.
class _ReviewSheet extends StatelessWidget {
  const _ReviewSheet({required this.item});

  final GapItem item;

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final g = item;
    final diff = g.differenceMinor;
    final details =
        '${g.detail}. ${GapText.paid} ${_kes(g.paidMinor ?? 0)}; '
        '${GapText.recovered} ${_kes(g.recoveredMinor ?? 0)}; '
        '${GapText.difference} ${_kes(diff.abs())} '
        '${diff >= 0 ? 'more recovered than paid' : 'less recovered than paid'}.';
    return SheetBody(
      title: GapText.reviewTitle,
      children: [
        Text(g.detail),
        const SizedBox(height: 12),
        _Line(GapText.paid, _kes(g.paidMinor ?? 0)),
        _Line(GapText.recovered, _kes(g.recoveredMinor ?? 0)),
        _Line(
          GapText.difference,
          '${_kes(diff.abs())} '
          '${diff >= 0 ? 'more recovered than paid' : 'less recovered than paid'}',
        ),
        const SizedBox(height: 12),
        Text(GapText.reviewWhy, style: TextStyle(color: colors.textMuted)),
        const SizedBox(height: 16),
        OutlinedButton(
          key: const Key('gap-ask'),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: details));
            if (context.mounted) showNote(context, GapText.copied);
          },
          child: const Text(GapText.ask),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          key: const Key('gap-leave'),
          onPressed: () => Navigator.pop(context),
          child: const Text(GapText.leave),
        ),
        const SizedBox(height: 12),
        const Align(
          alignment: AlignmentDirectional.centerStart,
          child: Tag(GapText.decision, tone: Tone.warning),
        ),
        const SizedBox(height: 4),
        Text(GapText.decisionWhy, style: TextStyle(color: colors.textMuted)),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(color: PesaColors.of(context).textMuted)),
        Text(value, style: Theme.of(context).textTheme.titleMedium),
      ],
    ),
  );
}
