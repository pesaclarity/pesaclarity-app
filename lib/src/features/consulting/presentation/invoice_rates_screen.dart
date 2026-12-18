import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../domain/consulting/billing/billing.dart' show MissingRateError;
import '../../../domain/consulting/billing/fx_choice.dart';
import '../../../domain/consulting/billing/invoice_status.dart';
import '../../../domain/hours/hours.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/beside_or_under.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/billing_providers.dart';
import '../application/invoice_providers.dart';
import '../application/rate_providers.dart';
import '../application/timesheet_providers.dart' show daysLabel;
import 'invoices_screen.dart';
import 'ledger_parts.dart';
import 'posting_gaps_cards.dart';
import 'rate_picker_sheet.dart';

/// A consulting invoice's totals and rates (mockup 18 A): each rate can be
/// changed while the invoice is a draft, and "I confirm these rates" must
/// be ticked before it can be issued. Everything works offline.
class InvoiceRatesScreen extends ConsumerStatefulWidget {
  const InvoiceRatesScreen({required this.invoiceId, super.key});

  final int invoiceId;

  @override
  ConsumerState<InvoiceRatesScreen> createState() => _InvoiceRatesScreenState();
}

String _sourceText(RateChoice r) => switch (r.source) {
  RateSource.client =>
    'Client agreed rate · from ${shortDate(r.effectiveFrom)}',
  RateSource.engagement =>
    'Engagement rate · from ${shortDate(r.effectiveFrom)}',
  RateSource.previous => 'Last used · ${shortDate(r.effectiveFrom)}',
  RateSource.online => 'Online suggestion · ${shortDate(r.effectiveFrom)}',
  RateSource.manual || RateSource.statutory => 'Entered by you',
};

class _InvoiceRatesScreenState extends ConsumerState<InvoiceRatesScreen> {
  RateChoice? _fees;
  RateChoice? _expenses;
  bool _picked = false;
  bool _confirmed = false;
  bool _busy = false;
  String? _error;

  Future<void> _change(InvoiceRatesView inv, RatePart part) async {
    final picked = await showRatePicker(
      context,
      invoice: inv,
      part: part,
      current: part == RatePart.fees ? _fees : _expenses,
    );
    if (picked == null || !mounted) return;
    if (picked.saveForClient && inv.clientId != null) {
      try {
        await ref
            .read(invoiceRatesActionsProvider)
            .saveForClient(inv.clientId!, picked.rate);
        ref.invalidate(rateOptionsProvider(inv.id));
      } on Object {
        if (mounted) {
          setState(
            () => _error =
                'The rate is used here but was not saved for the client. '
                'Try again from Change.',
          );
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _picked = true;
      _confirmed = false;
      if (part == RatePart.fees) {
        _fees = picked.rate;
        _expenses ??= picked.rate;
      } else {
        _expenses = picked.rate;
      }
    });
  }

  Future<void> _confirm(InvoiceRatesView inv, bool on) async {
    if (!on) {
      setState(() => _confirmed = false);
      return;
    }
    await _run(() async {
      await ref
          .read(invoiceRatesActionsProvider)
          .confirm(
            inv.id,
            fees: _fees!,
            reimbursement: _expenses == null || _expenses == _fees
                ? null
                : _expenses,
          );
      if (mounted) setState(() => _confirmed = true);
    });
  }

  /// Issuing twice is harmless: the repository returns the issued
  /// invoice unchanged, and the button is off while it runs.
  Future<void> _issue(InvoiceRatesView inv) =>
      _run(() => ref.read(invoiceRatesActionsProvider).issue(inv.id));

  /// Runs [action] once at a time; a failure leaves everything as it was
  /// and says so, and the person can try again.
  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on MissingRateError {
      if (mounted) {
        setState(() {
          _confirmed = false;
          _error =
              'No confirmed rate on the invoice yet. Confirm the rates, '
              'then issue.';
        });
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = notSaved(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(invoiceRatesProvider(widget.invoiceId));
    final inv = loaded.value;
    final options = ref.watch(rateOptionsProvider(widget.invoiceId)).value;
    if (inv == null) {
      return Scaffold(
        appBar: AppBar(),
        body: loaded.hasError
            ? ErrorView(
                'This invoice could not load.',
                onRetry: () =>
                    ref.invalidate(invoiceRatesProvider(widget.invoiceId)),
              )
            : const LoadingView(),
      );
    }
    if (!_picked) {
      _fees = inv.feesRate ?? options?.suggested;
      _expenses = inv.reimbursementRate ?? _fees;
      _confirmed = inv.confirmed && inv.isDraft ? _confirmed : inv.confirmed;
    }
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    String money(int minor, String code) =>
        formatMoney(Money(minor, currency: code), alwaysShowMinorUnits: true);
    final cur = inv.currency;
    final ref_ = inv.reference ?? cur;
    int at(int minor, RateChoice? r) =>
        r == null ? 0 : convertMinor(minor, cur, ref_, r.rateMicros);
    final ready =
        !inv.needsRate ||
        (_fees != null && (inv.costsMinor == 0 || _expenses != null));
    final canIssue = inv.isDraft && (!inv.needsRate || _confirmed) && !_busy;

    Widget rateRow(RatePart part, int minor, RateChoice? r) => Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ledgerGutter,
        vertical: 8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BesideOrUnder(
            lead: Text(
              part == RatePart.fees
                  ? 'Professional fees'
                  : 'Expense reimbursements',
              style: theme.textTheme.bodyLarge,
            ),
            end: inv.isDraft
                ? TextButton(
                    key: Key('rates-change-${part.name}'),
                    onPressed: _busy ? null : () => _change(inv, part),
                    child: Text(r == null ? 'Choose' : 'Change'),
                  )
                : const SizedBox.shrink(),
          ),
          Text(
            r == null
                ? '$cur → $ref_ · no rate yet'
                : '$cur → $ref_ · ${money(at(minor, r), ref_)}',
            style: theme.textTheme.bodyMedium!.copyWith(
              color: colors.textMuted,
            ),
          ),
          if (r != null) ...[
            const SizedBox(height: 4),
            FigureText(
              '1 $cur = ${formatRateMicros(r.rateMicros)} $ref_',
              style: AppTypography.rowAmount(theme.colorScheme.onSurface),
            ),
            const SizedBox(height: 4),
            Tag(_sourceText(r)),
          ],
        ],
      ),
    );

    final row = inv.isDraft
        ? null
        : ref.watch(invoiceRowProvider(widget.invoiceId)).value;
    final partly =
        row != null &&
        row.paidMinor > 0 &&
        row.outstandingMinor > 0 &&
        row.status != InvoiceStatus.forfeited;
    final muted = theme.textTheme.bodySmall!.copyWith(color: colors.textMuted);

    return Scaffold(
      appBar: AppBar(
        title: Text(inv.isDraft ? 'Draft invoice' : '${inv.number} · Issued'),
      ),
      body: ListView(
        padding: ledgerList(context, top: 0),
        children: [
          LedgerPadded(InvoiceGapsCard(invoiceId: widget.invoiceId)),
          LedgerPadded(
            Text(
              '${inv.clientName} · $cur'
              '${row?.dueOn == null ? '' : ' · due ${shortDate(row!.dueOn!)}'}',
              style: muted,
            ),
          ),
          LedgerHero(
            key: const Key('invoice-hero'),
            label: partly ? 'Still owed' : 'Amount',
            currency: cur,
            minor: partly
                ? row.outstandingMinor
                : inv.feesMinor + inv.costsMinor,
            caption: row == null ? 'Draft · not issued yet' : statusLabel(row),
          ),
          _Lines(inv.id, currency: cur),
          const SizedBox(height: 8),
          LedgerFigures([
            LabelValueRow(
              label: 'Professional fees',
              value: money(inv.feesMinor, cur),
            ),
            LabelValueRow(
              label: 'Expense reimbursements',
              value: money(inv.costsMinor, cur),
            ),
            LabelValueRow(
              label: 'Total',
              strong: true,
              value: money(inv.feesMinor + inv.costsMinor, cur),
            ),
          ]),
          if (inv.needsRate) ...[
            const LedgerSection('Rates'),
            Column(
              key: const Key('rates-card'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                rateRow(RatePart.fees, inv.feesMinor, _fees),
                if (inv.costsMinor > 0) ...[
                  const LedgerHair(),
                  rateRow(RatePart.expenses, inv.costsMinor, _expenses),
                ],
                LedgerFigures([
                  // The split shows only when there is a reimbursement.
                  if (ready && inv.costsMinor > 0) ...[
                    LabelValueRow(
                      label: 'Fees',
                      value: money(at(inv.feesMinor, _fees), ref_),
                    ),
                    LabelValueRow(
                      label: 'Reimbursement',
                      value: money(at(inv.costsMinor, _expenses), ref_),
                    ),
                  ],
                  if (ready)
                    LabelValueRow(
                      label: 'Total in $ref_',
                      detail: 'at the rates above',
                      strong: true,
                      value: money(
                        at(inv.feesMinor, _fees) +
                            at(inv.costsMinor, _expenses),
                        ref_,
                      ),
                    ),
                ]),
              ],
            ),
            if (inv.isDraft) ...[
              const LedgerHair(),
              CheckboxListTile(
                key: const Key('rates-confirm'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: const EdgeInsetsDirectional.only(
                  start: ledgerGutter - 4,
                  end: ledgerGutter,
                ),
                value: _confirmed,
                onChanged: !ready || _busy
                    ? null
                    : (v) => _confirm(inv, v ?? false),
                title: const Text('I confirm these rates *'),
                subtitle: const Text(
                  'Required before issuing. The rates are saved on the '
                  'invoice.',
                ),
              ),
              const LedgerHair(),
            ],
          ],
          if (_error != null)
            LedgerPadded(
              top: 12,
              ProblemNote(_error!, key: const Key('rates-error')),
            ),
          if (inv.isDraft) ...[
            LedgerPadded(
              top: 16,
              Text(
                'Issuing assigns the next number and locks the rate. Time '
                'and expenses are marked billed. Until then this stays a '
                'draft.',
                style: muted.copyWith(height: 1.5),
              ),
            ),
            LedgerPadded(
              top: 16,
              SizedBox(
                width: double.infinity,
                height: Layout.minTouch,
                child: FilledButton(
                  key: const Key('rates-issue'),
                  onPressed: canIssue ? () => _issue(inv) : null,
                  child: Text(
                    inv.nextNumber == null
                        ? 'Issue invoice'
                        : 'Issue ${inv.nextNumber}',
                    maxLines: 1,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
            if (inv.needsRate && !_confirmed)
              LedgerPadded(
                top: 8,
                Text(
                  'Tick "I confirm these rates" to issue',
                  textAlign: TextAlign.center,
                  style: muted,
                ),
              ),
          ] else ...[
            InvoicePaymentActions(inv.id),
            LedgerPadded(
              top: 16,
              Text(
                "Issued invoices keep their rate. Changing the client's "
                "rate later won't change this invoice.",
                style: muted.copyWith(height: 1.5),
              ),
            ),
          ],
          LedgerPadded(
            top: 12,
            Row(
              children: [
                Icon(Icons.wifi_off, size: 16, color: colors.textMuted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Works offline. Online rates are only a suggestion.',
                    style: muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The invoice's fee lines and its reimbursement line with the supplier
/// originals under it (mockup 12 B).
class _Lines extends ConsumerWidget {
  const _Lines(this.invoiceId, {required this.currency});
  final int invoiceId;
  final String currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(invoiceLinesProvider(invoiceId)).value;
    if (data == null || data.lines.isEmpty) return const SizedBox.shrink();
    String money(int minor, String code) =>
        formatMoney(Money(minor, currency: code), alwaysShowMinorUnits: true);
    final fees = [
      for (final l in data.lines)
        if (l.kind == 'fees') l,
    ];
    final costs = [
      for (final l in data.lines)
        if (l.kind != 'fees') l,
    ];
    return Column(
      key: const Key('invoice-lines'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const LedgerSection('Lines'),
        if (fees.isNotEmpty) const LedgerPadded(top: 8, LedgerCaps('Fees')),
        LedgerFigures([
          for (final l in fees)
            LabelValueRow(
              label: l.name,
              detail: l.minutes == null || l.rateMinor == null
                  ? null
                  : '${hoursText(l.minutes!)} h · '
                        '${daysLabel(l.minutes!, perDay: l.minutesPerDay ?? 480)}'
                        ' × ${money(l.rateMinor!, currency)}',
              value: money(l.amountMinor, currency),
            ),
        ]),
        if (costs.isNotEmpty) ...[
          const LedgerPadded(top: 8, LedgerCaps('Reimbursable')),
          LedgerFigures([
            for (final l in costs)
              LabelValueRow(
                label: '${l.name} (${data.costs.length})',
                detail: 'approved amount',
                value: money(l.amountMinor, currency),
              ),
            for (final c in data.costs)
              LabelValueRow(
                label: '${c.supplier} · ${shortDate(c.spentOn)}',
                detail: 'original',
                value: money(c.amountMinor, c.currency),
              ),
          ]),
        ],
        // Mockup 12 B: the tax line. No tax is added to these invoices;
        // the treatment (such as export of services) is the consultant's
        // to confirm.
        LedgerFigures([
          LabelValueRow(
            key: const Key('invoice-tax'),
            label: 'Tax · 0%',
            detail: 'No VAT charged. Verify the treatment with KRA',
            value: money(0, currency),
          ),
        ]),
      ],
    );
  }
}
