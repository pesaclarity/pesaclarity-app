import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/consulting/retainer.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../application/client_providers.dart';

/// What mockup 21 says.
abstract final class RetainerLinkText {
  static const link = 'Link invoice';
  static String noInvoice(String money) => 'No invoice linked · $money';
  static const linkedDraft = 'Draft · linked by you';
  static const openDraft = 'Open draft';
  static const unlink = 'Unlink';
  static String title(String month) => 'Link an invoice to $month';
  static String intro(String client, String currency) =>
      'Drafts for $client in $currency not linked to another month.';
  static const none =
      'No draft to link. Draft the invoice from New invoice, then link it '
      'here.';
  static const differs = 'amount differs';
  static const what =
      'Linking only records which invoice covers the month. It does not '
      'issue, change or number the invoice.';
  static String confirm(String month) => 'Link to $month';
  static const cancel = 'Cancel';
  static const linked =
      'Linked. The month will not draft a second invoice. Unlink from the '
      "month's menu while the invoice is still a draft.";
  static const unlinkRefused = 'An issued invoice stays linked to its month.';
}

/// `Dec 2026` for `2026-12`.
String periodLabel(String period) {
  final parts = period.split('-');
  return monthLabel(YearMonth(int.parse(parts[0]), int.parse(parts[1])));
}

/// One month of the retainer schedule (mockup 21 A, C).
class RetainerMonthRow extends ConsumerWidget {
  const RetainerMonthRow({
    required this.engagementId,
    required this.month,
    super.key,
  });

  final int engagementId;
  final RetainerMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = month;
    final label = periodLabel(r.period);
    final money = moneyText(r.amountMinor, r.currency);
    if (r.invoiceId == null) {
      return ListTile(
        key: Key('retainer-${r.period}'),
        title: Text(label),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(RetainerLinkText.noInvoice(money)),
            const SizedBox(height: 4),
            OutlinedButton(
              key: Key('retainer-link-${r.period}'),
              onPressed: () => showLinkInvoiceSheet(context, engagementId, r),
              child: Semantics(
                label: '${RetainerLinkText.link} to $label',
                excludeSemantics: true,
                child: const Text(RetainerLinkText.link),
              ),
            ),
          ],
        ),
      );
    }
    if (r.linkedDraft) {
      return ListTile(
        key: Key('retainer-${r.period}'),
        title: Text(label),
        subtitle: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${RetainerLinkText.linkedDraft} · $money'),
            OutlinedButton(
              key: Key('retainer-open-${r.period}'),
              onPressed: () =>
                  context.push(AppRoutes.consultingInvoice(r.invoiceId!)),
              child: const Text(RetainerLinkText.openDraft),
            ),
            PopupMenuButton<void>(
              key: Key('retainer-menu-${r.period}'),
              tooltip: 'More for $label',
              itemBuilder: (context) => [
                PopupMenuItem<void>(
                  key: Key('retainer-unlink-${r.period}'),
                  onTap: () async {
                    final done = await unlinkRetainerInvoice(
                      ref,
                      engagementId,
                      r.period,
                    );
                    if (!done && context.mounted) {
                      showNote(context, RetainerLinkText.unlinkRefused);
                    }
                  },
                  child: const Text(RetainerLinkText.unlink),
                ),
              ],
            ),
          ],
        ),
      );
    }
    return ListTile(
      key: Key('retainer-${r.period}'),
      title: Text(label),
      subtitle: Text([money, ?r.invoiceNumber].join(' · ')),
      trailing: Tag(
        r.status.label,
        tone: switch (r.status) {
          RetainerStatus.paid => Tone.success,
          RetainerStatus.sent => Tone.warning,
          RetainerStatus.planned => Tone.info,
        },
      ),
    );
  }
}

/// "Link an invoice to …" (mockup 21 B).
Future<void> showLinkInvoiceSheet(
  BuildContext context,
  int engagementId,
  RetainerMonth month,
) => showAppSheet<void>(
  context: context,
  builder: (context) =>
      _LinkInvoiceSheet(engagementId: engagementId, month: month),
);

class _LinkInvoiceSheet extends ConsumerStatefulWidget {
  const _LinkInvoiceSheet({required this.engagementId, required this.month});

  final int engagementId;
  final RetainerMonth month;

  @override
  ConsumerState<_LinkInvoiceSheet> createState() => _LinkInvoiceSheetState();
}

class _LinkInvoiceSheetState extends ConsumerState<_LinkInvoiceSheet> {
  int? _picked;
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final label = periodLabel(widget.month.period);
    final key = (
      engagementId: widget.engagementId,
      period: widget.month.period,
    );
    final drafts = ref.watch(linkableDraftsProvider(key)).value;
    final client =
        ref.watch(engagementProvider(widget.engagementId)).value?.clientName ??
        '';
    return SheetBody(
      title: RetainerLinkText.title(label),
      children: [
        Text(
          RetainerLinkText.intro(client, widget.month.currency),
          style: TextStyle(color: colors.textMuted),
        ),
        const SizedBox(height: 8),
        if (drafts == null)
          const LoadingView()
        else if (drafts.isEmpty)
          const Text(RetainerLinkText.none, key: Key('retainer-link-none'))
        else
          RadioGroup<int>(
            groupValue: _picked,
            onChanged: (v) => setState(() => _picked = v),
            child: Column(
              children: [
                for (final d in drafts)
                  RadioListTile<int>(
                    key: Key('retainer-draft-${d.invoice.id}'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.trailing,
                    value: d.invoice.id,
                    title: Text(
                      'Draft · '
                      '${moneyText(d.invoice.totalMinor, d.invoice.currency)}',
                    ),
                    subtitle: Text(
                      [
                        if (d.invoice.serviceFrom case final f?)
                          'from ${dayLabel(f)}',
                        if (d.amountDiffers) RetainerLinkText.differs,
                      ].join(' · '),
                      style: d.amountDiffers
                          ? const TextStyle(fontWeight: FontWeight.w600)
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Text(RetainerLinkText.what, style: TextStyle(color: colors.textMuted)),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('retainer-link-confirm'),
          onPressed: _picked == null || _saving
              ? null
              : () async {
                  setState(() => _saving = true);
                  final navigator = Navigator.of(context);
                  await linkRetainerInvoice(
                    ref,
                    widget.engagementId,
                    widget.month.period,
                    _picked!,
                  );
                  navigator.pop();
                },
          child: Text(RetainerLinkText.confirm(label)),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(RetainerLinkText.cancel),
        ),
      ],
    );
  }
}
