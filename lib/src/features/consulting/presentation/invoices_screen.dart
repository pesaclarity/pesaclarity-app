import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/clock.dart';
import '../../../domain/consulting/billing/invoice_status.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_formats.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/beside_or_under.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/invoice_providers.dart';

String _money(int minor, String code) =>
    formatMoney(Money(minor, currency: code), alwaysShowMinorUnits: true);

String statusLabel(InvoiceRowView r) => switch (r.status) {
  InvoiceStatus.draft => 'Draft',
  InvoiceStatus.issued => 'Issued',
  InvoiceStatus.partPaid => 'Part paid',
  InvoiceStatus.paid => 'Paid',
  InvoiceStatus.overdue =>
    'Overdue · ${r.daysLate} ${r.daysLate == 1 ? 'day' : 'days'} late',
  InvoiceStatus.forfeited => 'Forfeited',
};

Tone _tone(InvoiceStatus s) => switch (s) {
  InvoiceStatus.paid => Tone.success,
  InvoiceStatus.overdue || InvoiceStatus.partPaid => Tone.warning,
  _ => Tone.info,
};

/// Invoices by status (mockup 16 A). Overdue is worked out from the due
/// date; it cannot be set by hand.
class ConsultingInvoicesScreen extends ConsumerStatefulWidget {
  const ConsultingInvoicesScreen({this.clientId, super.key});

  final int? clientId;

  @override
  ConsumerState<ConsultingInvoicesScreen> createState() =>
      _ConsultingInvoicesScreenState();
}

class _ConsultingInvoicesScreenState
    extends ConsumerState<ConsultingInvoicesScreen> {
  InvoiceStatus? _filter;

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(invoiceRowsProvider(widget.clientId));
    final rows = loaded.value;
    final shown = [
      for (final r in rows ?? const <InvoiceRowView>[])
        if (_filter == null || r.status == _filter) r,
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Invoices'),
        actions: [
          AddButton(
            key: const Key('invoices-new'),
            tooltip: 'New invoice',
            onPressed: () => context.push(AppRoutes.consultingNewInvoice),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: rows == null
          ? loaded.hasError
                ? ErrorView(
                    'Your invoices could not load.',
                    onRetry: () =>
                        ref.invalidate(invoiceRowsProvider(widget.clientId)),
                  )
                : const LoadingView()
          : ListView(
              padding: Layout.screenList(context),
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (s, label) in [
                      (null, 'All'),
                      (InvoiceStatus.draft, 'Draft'),
                      (InvoiceStatus.issued, 'Issued'),
                      (InvoiceStatus.partPaid, 'Part paid'),
                      (InvoiceStatus.paid, 'Paid'),
                      (InvoiceStatus.overdue, 'Overdue'),
                      (InvoiceStatus.forfeited, 'Forfeited'),
                    ])
                      ChoiceChip(
                        key: Key('invoices-filter-${s?.name ?? 'all'}'),
                        label: Text(label),
                        selected: _filter == s,
                        onSelected: (_) => setState(() => _filter = s),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (shown.isEmpty)
                  const EmptyNote('No invoices here.')
                else
                  Card(
                    child: Column(
                      children: [for (final r in shown) _InvoiceTile(r)],
                    ),
                  ),
                const SizedBox(height: 12),
                const Notice(
                  'Overdue is set automatically once the due date passes. '
                  'You cannot set it by hand.',
                ),
              ],
            ),
    );
  }
}

class _InvoiceTile extends StatelessWidget {
  const _InvoiceTile(this.r);
  final InvoiceRowView r;

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final extra = switch (r.status) {
      InvoiceStatus.partPaid || InvoiceStatus.overdue when r.paidMinor > 0 =>
        '${_money(r.paidMinor, r.currency)} paid · '
            '${_money(r.outstandingMinor, r.currency)} left',
      InvoiceStatus.issued when r.dueOn != null => 'due ${shortDate(r.dueOn!)}',
      InvoiceStatus.forfeited => 'written off',
      _ => null,
    };
    return ListTile(
      key: Key('invoice-${r.id}'),
      title: BesideOrUnder(
        gap: 8,
        lead: Text(
          '${r.number ?? 'Draft'}'
          '${r.serviceFrom == null ? '' : ' · ${monthName(YearMonth(r.serviceFrom!.year, r.serviceFrom!.month)).substring(0, 3)}'}',
        ),
        end: Text(_money(r.totalMinor, r.currency)),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Tag(statusLabel(r), tone: _tone(r.status)),
                if (extra != null) Text(extra),
              ],
            ),
            if (r.status == InvoiceStatus.partPaid ||
                (r.status == InvoiceStatus.overdue && r.paidMinor > 0)) ...[
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: r.paidMinor / r.totalMinor,
                color: colors.success,
                backgroundColor: colors.border,
              ),
            ],
          ],
        ),
      ),
      onTap: () => context.push(AppRoutes.consultingInvoice(r.id)),
    );
  }
}

/// Record a payment (mockup 16 B): full or partial, with optional
/// withholding and bank charge, and, for money that landed in another
/// currency, what landed. Saves all parts or none.
class RecordPaymentSheet extends ConsumerStatefulWidget {
  const RecordPaymentSheet(this.invoice, {super.key});
  final InvoiceRowView invoice;

  @override
  ConsumerState<RecordPaymentSheet> createState() => _RecordPaymentSheetState();
}

class _RecordPaymentSheetState extends ConsumerState<RecordPaymentSheet> {
  bool _full = true;
  final _amount = TextEditingController();
  final _wht = TextEditingController();
  final _charge = TextEditingController();
  final _received = TextEditingController();
  final _receivedIn = TextEditingController();
  String? _error;

  @override
  void dispose() {
    for (final c in [_amount, _wht, _charge, _received, _receivedIn]) {
      c.dispose();
    }
    super.dispose();
  }

  int _opt(TextEditingController c, String code) =>
      c.text.trim().isEmpty ? 0 : parseMoneyMinor(c.text, currency: code) ?? -1;

  @override
  Widget build(BuildContext context) {
    final inv = widget.invoice;
    final code = inv.currency;
    final wht = _opt(_wht, code);
    final charge = _opt(_charge, code);
    final paid = _full
        ? inv.outstandingMinor - (wht > 0 ? wht : 0) - (charge > 0 ? charge : 0)
        : parseMoneyMinor(_amount.text, currency: code);
    final other = _receivedIn.text.trim().toUpperCase();
    final received = other.isEmpty
        ? null
        : parseMoneyMinor(_received.text, currency: other);
    final valid =
        paid != null &&
        paid > 0 &&
        wht >= 0 &&
        charge >= 0 &&
        paid + wht + charge <= inv.outstandingMinor &&
        (other.isEmpty || received != null);
    final left = valid ? inv.outstandingMinor - paid - wht - charge : null;
    return SheetBody(
      title: 'Record payment',
      subtitle:
          '${inv.number} · ${_money(inv.outstandingMinor, code)} outstanding',
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              key: const Key('pay-full'),
              label: Text('Full ${_money(inv.outstandingMinor, code)}'),
              selected: _full,
              onSelected: (_) => setState(() => _full = true),
            ),
            ChoiceChip(
              key: const Key('pay-partial'),
              label: const Text('Partial'),
              selected: !_full,
              onSelected: (_) => setState(() => _full = false),
            ),
          ],
        ),
        if (!_full) ...[
          const SizedBox(height: 12),
          TextField(
            key: const Key('pay-amount'),
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Amount received',
              suffixText: code,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          key: const Key('pay-wht'),
          controller: _wht,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Tax withheld',
            suffixText: code,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('pay-charge'),
          controller: _charge,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Bank charge',
            suffixText: code,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('pay-received'),
          controller: _received,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Landed'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('pay-received-in'),
          controller: _receivedIn,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Landed in'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        const Text(
          'Tax, charge and landed are optional. Paid into an account in '
          'another currency? Enter what landed and its currency; the app '
          'shows the FX difference against the invoice rate.',
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          ProblemNote(_error!),
        ],
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: Layout.minTouch,
          child: FilledButton(
            key: const Key('pay-save'),
            onPressed: !valid
                ? null
                : () async {
                    try {
                      await ref
                          .read(invoicePaymentsProvider)
                          .record(
                            inv.id,
                            on: CalendarDate.local(ref.read(clockProvider)()),
                            paidMinor: paid,
                            withheldMinor: wht,
                            bankChargeMinor: charge,
                            receivedMinor: received,
                            receivedCurrency: other.isEmpty ? null : other,
                          );
                      if (context.mounted) Navigator.of(context).pop();
                    } on Object catch (e) {
                      setState(() => _error = 'Not saved: $e');
                    }
                  },
            child: Text(
              left == null || left == 0
                  ? 'Save'
                  : 'Save · ${_money(left, code)} left',
              maxLines: 1,
            ),
          ),
        ),
      ],
    );
  }
}

/// Mark as forfeited (mockup 16 B, later): a reversible write-off of what
/// remains, with a reason. Nothing is deleted.
class ForfeitSheet extends ConsumerStatefulWidget {
  const ForfeitSheet(this.invoice, {super.key});
  final InvoiceRowView invoice;

  @override
  ConsumerState<ForfeitSheet> createState() => _ForfeitSheetState();
}

class _ForfeitSheetState extends ConsumerState<ForfeitSheet> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final inv = widget.invoice;
    return SheetBody(
      title: 'Mark as forfeited',
      subtitle:
          'Remaining ${_money(inv.outstandingMinor, inv.currency)} on '
          '${inv.number}',
      children: [
        TextField(
          key: const Key('forfeit-reason'),
          controller: _reason,
          decoration: const InputDecoration(labelText: 'Reason'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        const Text(
          'Recorded as a write-off (bad debt). Overdue reminders stop. You '
          'can reverse it; nothing is deleted.',
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: Layout.minTouch,
          child: OutlinedButton(
            key: const Key('forfeit-save'),
            onPressed: _reason.text.trim().isEmpty
                ? null
                : () async {
                    await ref
                        .read(invoicePaymentsProvider)
                        .forfeit(
                          inv.id,
                          on: CalendarDate.local(ref.read(clockProvider)()),
                          reason: _reason.text.trim(),
                        );
                    if (context.mounted) Navigator.of(context).pop();
                  },
            child: const Text('Forfeit', maxLines: 1),
          ),
        ),
      ],
    );
  }
}

/// The payment actions under an issued invoice.
class InvoicePaymentActions extends ConsumerWidget {
  const InvoicePaymentActions(this.invoiceId, {super.key});
  final int invoiceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final row = ref.watch(invoiceRowProvider(invoiceId)).value;
    if (row == null || row.number == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: [Tag(statusLabel(row), tone: _tone(row.status))],
        ),
        if (row.outstandingMinor > 0) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: Layout.minTouch,
            child: FilledButton(
              key: const Key('invoice-pay'),
              onPressed: () => showAppSheet<void>(
                context: context,
                builder: (_) => RecordPaymentSheet(row),
              ),
              child: const Text('Record payment', maxLines: 1),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: Layout.minTouch,
            child: OutlinedButton(
              key: const Key('invoice-forfeit'),
              onPressed: () => showAppSheet<void>(
                context: context,
                builder: (_) => ForfeitSheet(row),
              ),
              child: const Text('Mark as forfeited', maxLines: 1),
            ),
          ),
        ],
      ],
    );
  }
}
