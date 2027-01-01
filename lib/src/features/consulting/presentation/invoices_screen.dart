import 'dart:math' show Random;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/balance_visibility.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/clock.dart';
import '../../../domain/consulting/billing/fx_choice.dart'
    show formatRateMicros;
import '../../../domain/consulting/billing/invoice_status.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_formats.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/beside_or_under.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/search_decoration.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../lending/application/lending_actions.dart';
import '../application/home_providers.dart' show OwedAge, owedAgeOf;
import '../application/invoice_filter.dart';
import '../application/invoice_providers.dart';
import 'owed_age.dart';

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

/// Invoices by status (mockup 16 A). Overdue is worked out from the due
/// date; it cannot be set by hand.
class ConsultingInvoicesScreen extends ConsumerStatefulWidget {
  const ConsultingInvoicesScreen({
    this.clientId,
    this.asTab = false,
    super.key,
  });

  final int? clientId;

  /// Shown as a consulting space's Invoices tab.
  final bool asTab;

  @override
  ConsumerState<ConsultingInvoicesScreen> createState() =>
      _ConsultingInvoicesScreenState();
}

class _ConsultingInvoicesScreenState
    extends ConsumerState<ConsultingInvoicesScreen> {
  var _f = const InvoiceFilter();

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(invoiceRowsProvider(widget.clientId));
    final rows = loaded.value;
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final shown = _f.apply(rows ?? const <InvoiceRowView>[], today);
    final totals = invoiceTotals(shown);
    final actions = [
      IconButton(
        key: const Key('invoices-template'),
        tooltip: 'Invoice template',
        icon: const Icon(Icons.article_outlined),
        onPressed: () => context.push(AppRoutes.consultingTemplate),
      ),
      IconButton(
        key: const Key('invoices-reconcile'),
        tooltip: 'Match payments',
        icon: const Icon(Icons.compare_arrows),
        onPressed: () => context.push(AppRoutes.consultingReconciliation),
      ),
      AddButton(
        key: const Key('invoices-new'),
        tooltip: 'New invoice',
        onPressed: () => context.push(AppRoutes.consultingNewInvoice),
      ),
    ];
    final hidden = AmountsHidden.of(context);
    // Ledger: lines run to the screen's edges and keep the gutter
    // themselves; the rest sits in the gutter.
    Widget padded(Widget child, {double top = 0, double bottom = 0}) => Padding(
      padding: EdgeInsets.fromLTRB(ledgerGutter, top, ledgerGutter, bottom),
      child: child,
    );
    final children = rows == null
        ? <Widget>[
            padded(
              loaded.hasError
                  ? ErrorView(
                      'Your invoices could not load.',
                      onRetry: () =>
                          ref.invalidate(invoiceRowsProvider(widget.clientId)),
                    )
                  : const LoadingView(),
            ),
          ]
        : <Widget>[
            ..._aging(context, rows),
            padded(
              top: 14,
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('invoices-search'),
                      decoration: searchDecoration(
                        context,
                        hint: 'Search invoices',
                      ),
                      onChanged: (v) =>
                          setState(() => _f = _f.copyWith(query: v)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    key: const Key('invoices-filters'),
                    tooltip: 'Filters',
                    isSelected: _f.narrowed,
                    icon: const Icon(Icons.tune),
                    onPressed: () async {
                      final next = await showInvoiceFilterSheet(
                        context,
                        rows,
                        _f,
                      );
                      if (next != null) setState(() => _f = next);
                    },
                  ),
                ],
              ),
            ),
            padded(
              top: 12,
              bottom: 4,
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ChoiceMenu<InvoiceStatus?>(
                    key: const Key('invoices-status'),
                    name: 'Status',
                    highlight: _f.status != null,
                    options: const [
                      (null, 'All statuses'),
                      (InvoiceStatus.draft, 'Draft'),
                      (InvoiceStatus.issued, 'Issued'),
                      (InvoiceStatus.partPaid, 'Part paid'),
                      (InvoiceStatus.paid, 'Paid'),
                      (InvoiceStatus.overdue, 'Overdue'),
                      (InvoiceStatus.forfeited, 'Forfeited'),
                    ],
                    value: _f.status,
                    itemKey: (s) => Key('invoices-filter-${s?.name ?? 'all'}'),
                    onChanged: (s) =>
                        setState(() => _f = _f.copyWith(status: () => s)),
                  ),
                  if (_f.status != null)
                    TextButton(
                      key: const Key('invoices-status-clear'),
                      style: TextButton.styleFrom(
                        foregroundColor: PesaColors.of(context).link,
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () =>
                          setState(() => _f = _f.copyWith(status: () => null)),
                      child: const Text('Clear'),
                    ),
                ],
              ),
            ),
            if (totals.isNotEmpty)
              padded(
                bottom: 10,
                Column(
                  key: const Key('invoices-totals'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final t in totals.entries)
                      Padding(
                        key: Key('invoices-total-${t.key}'),
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          maskAmountsIf(
                            hidden,
                            'Total ${_money(t.value.totalMinor, t.key)} · '
                            'Outstanding '
                            '${_money(t.value.outstandingMinor, t.key)}',
                          ),
                          style: Theme.of(context).textTheme.bodySmall!
                              .copyWith(
                                color: PesaColors.of(context).textMuted,
                              ),
                        ),
                      ),
                  ],
                ),
              ),
            if (rows.isEmpty)
              EmptyAction(
                icon: Icons.receipt_long_outlined,
                title: 'No invoices yet',
                line: "Drafts aren't owed until issued.",
                action: 'New invoice',
                actionKey: const Key('invoices-empty-new'),
                onAction: () => context.push(AppRoutes.consultingNewInvoice),
              )
            else if (shown.isEmpty)
              const EmptyNote('No invoices here.')
            else
              for (final (i, r) in shown.indexed) ...[
                if (i > 0) const LedgerHair(),
                _InvoiceTile(r, showClient: widget.clientId == null),
              ],
            if (widget.clientId == null) ...[
              const SizedBox(height: 10),
              LedgerRow(
                key: const Key('invoices-legacy'),
                title: 'Older invoices',
                subtitle: 'Made before consulting billing',
                onTap: () => context.push(AppRoutes.consultingLegacy),
              ),
            ],
            padded(
              top: 14,
              Text(
                'Overdue is set automatically once the due date passes. '
                'You cannot set it by hand.',
                style: Theme.of(context).textTheme.bodySmall!.copyWith(
                  color: PesaColors.of(context).textMuted,
                  height: 1.5,
                ),
              ),
            ),
          ];
    if (widget.asTab) {
      return Scaffold(
        body: TabBody(
          child: ListView(
            padding: EdgeInsets.only(
              top: Layout.tabTop,
              bottom: Layout.tabEnd(context),
            ),
            children: [
              padded(TabHeader('Invoices', actions: actions)),
              ...children,
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Invoices'),
        actions: [...actions, const SizedBox(width: 8)],
      ),
      body: rows == null
          ? children.single
          : ListView(
              padding: EdgeInsets.only(top: 8, bottom: Layout.listEnd(context)),
              children: children,
            ),
    );
  }

  /// What is still owed, by how late, per currency (Ledger: a split bar
  /// and its parts under it). Drafts owe nothing yet; forfeited invoices
  /// stop counting as owed.
  List<Widget> _aging(BuildContext context, List<InvoiceRowView> rows) {
    final byCurrency = <String, List<int>>{};
    for (final r in rows) {
      if (r.number == null ||
          r.status == InvoiceStatus.forfeited ||
          r.outstandingMinor <= 0) {
        continue;
      }
      byCurrency.putIfAbsent(
        r.currency,
        () => List.filled(OwedAge.values.length, 0),
      )[owedAgeOf(r).index] += r.outstandingMinor;
    }
    if (byCurrency.isEmpty) return const [];
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final hidden = AmountsHidden.of(context);
    return [
      for (final MapEntry(key: code, value: parts) in byCurrency.entries)
        Padding(
          key: Key('invoices-aging-$code'),
          padding: const EdgeInsets.fromLTRB(ledgerGutter, 8, ledgerGutter, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: SizedBox(
                    height: 6,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, v) in parts.indexed)
                          if (v > 0) ...[
                            if (parts.take(i).any((p) => p > 0))
                              const SizedBox(width: 2),
                            Expanded(
                              flex: v,
                              child: ColoredBox(
                                color: owedAgeColor(context, OwedAge.values[i]),
                              ),
                            ),
                          ],
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                maskAmountsIf(
                  hidden,
                  [
                    for (final (i, v) in parts.indexed)
                      if (v > 0)
                        '${owedAgeLabels[OwedAge.values[i]]} '
                            '${_money(v, code)}',
                  ].join(' · '),
                ),
                style: theme.textTheme.bodySmall!.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ],
          ),
        ),
    ];
  }
}

/// An invoice as a Ledger line: the client, then its number, status and
/// what is left, and its amount.
class _InvoiceTile extends StatelessWidget {
  const _InvoiceTile(this.r, {required this.showClient});
  final InvoiceRowView r;

  /// Leads with the client; off in one client's own list.
  final bool showClient;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final hidden = AmountsHidden.of(context);
    final extra = switch (r.status) {
      InvoiceStatus.partPaid || InvoiceStatus.overdue when r.paidMinor > 0 =>
        '${_money(r.paidMinor, r.currency)} paid · '
            '${_money(r.outstandingMinor, r.currency)} left',
      InvoiceStatus.issued when r.dueOn != null => 'due ${shortDate(r.dueOn!)}',
      InvoiceStatus.forfeited => 'written off',
      _ => null,
    };
    final number =
        '${r.number ?? 'Draft'}'
        '${r.serviceFrom == null ? '' : ' · ${monthName(YearMonth(r.serviceFrom!.year, r.serviceFrom!.month)).substring(0, 3)}'}';
    final statusInk = switch (r.status) {
      InvoiceStatus.overdue => theme.colorScheme.error,
      InvoiceStatus.paid => colors.successText,
      InvoiceStatus.draft || InvoiceStatus.partPaid => colors.warningOnSoft,
      _ => colors.textMuted,
    };
    final muted = theme.textTheme.bodySmall!.copyWith(color: colors.textMuted);
    final forfeited = r.status == InvoiceStatus.forfeited;
    final partly =
        r.status == InvoiceStatus.partPaid ||
        (r.status == InvoiceStatus.overdue && r.paidMinor > 0);
    return Semantics(
      button: true,
      child: InkWell(
        key: Key('invoice-${r.id}'),
        onTap: () => context.push(AppRoutes.consultingInvoice(r.id)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: ledgerGutter,
              vertical: 10,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BesideOrUnder(
                  gap: 12,
                  lead: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        showClient ? r.clientName : number,
                        style: theme.textTheme.bodyLarge!.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text.rich(
                        TextSpan(
                          children: [
                            if (showClient) TextSpan(text: '$number · '),
                            TextSpan(
                              text: statusLabel(r),
                              style: TextStyle(
                                color: statusInk,
                                fontWeight: r.status == InvoiceStatus.overdue
                                    ? FontWeight.w600
                                    : null,
                              ),
                            ),
                            if (extra != null)
                              TextSpan(
                                text: ' · ${maskAmountsIf(hidden, extra)}',
                              ),
                          ],
                        ),
                        style: muted,
                      ),
                    ],
                  ),
                  end: FigureText(
                    maskAmountsIf(hidden, _money(r.totalMinor, r.currency)),
                    style:
                        AppTypography.rowAmount(
                          forfeited
                              ? colors.textMuted
                              : theme.colorScheme.onSurface,
                        ).copyWith(
                          decoration: forfeited
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                  ),
                ),
                if (partly) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: r.paidMinor / r.totalMinor,
                      minHeight: 3,
                      color: colors.success,
                      backgroundColor: colors.border,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A friendly reason a save failed, kept short.
String notSaved(Object e) => switch (e) {
  StateError(:final message) => 'Not saved: $message.',
  ArgumentError(:final message) => 'Not saved: $message.',
  _ => 'Not saved. Nothing was changed; try again.',
};

/// A full-width save button that shows it is busy and cannot be pressed
/// twice while a save runs.
class SaveButton extends StatelessWidget {
  const SaveButton({
    required this.label,
    required this.busy,
    required this.onPressed,
    this.outlined = false,
    this.buttonKey,
    super.key,
  });

  /// Kept on the button itself, so finders and semantics reach it.
  final Key? buttonKey;
  final String label;
  final bool busy;
  final VoidCallback? onPressed;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final child = busy
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Text(label, maxLines: 1);
    final press = busy ? null : onPressed;
    return SizedBox(
      width: double.infinity,
      height: Layout.minTouch,
      child: Semantics(
        label: busy ? 'Saving' : null,
        child: outlined
            ? OutlinedButton(key: buttonKey, onPressed: press, child: child)
            : FilledButton(key: buttonKey, onPressed: press, child: child),
      ),
    );
  }
}

/// Runs [save] once at a time, keeping [busy] and [error] for the sheet.
mixin _Saving<T extends StatefulWidget> on State<T> {
  bool busy = false;
  String? error;

  Future<void> run(Future<void> Function() save) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await save();
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) setState(() => error = notSaved(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}

/// Record a payment (mockup 16 B): the day it was paid, full or partial,
/// with optional withholding and bank charge, linked to the bank or
/// M-Pesa transaction it arrived in, or confirmed on evidence to match
/// later. Shows what settles the invoice part by part. Saves all parts or
/// none, and once only.
class RecordPaymentSheet extends ConsumerStatefulWidget {
  const RecordPaymentSheet(this.invoice, {super.key});
  final InvoiceRowView invoice;

  @override
  ConsumerState<RecordPaymentSheet> createState() => _RecordPaymentSheetState();
}

class _RecordPaymentSheetState extends ConsumerState<RecordPaymentSheet>
    with _Saving {
  bool _full = true;

  /// One key per sheet: saving again (a retry) records nothing new.
  late final String _requestId =
      'pay-${widget.invoice.id}-'
      '${Random.secure().nextInt(1 << 32).toRadixString(36)}';
  late CalendarDate _on = CalendarDate.local(ref.read(clockProvider)());
  int? _tx;
  Future<List<ReceiptView>>? _receipts;
  CalendarDate? _receiptsFor;
  final _amount = TextEditingController();
  final _wht = TextEditingController();
  final _charge = TextEditingController();
  final _received = TextEditingController();
  final _receivedIn = TextEditingController();
  final _certificate = TextEditingController();

  @override
  void dispose() {
    for (final c in [
      _amount,
      _wht,
      _charge,
      _received,
      _receivedIn,
      _certificate,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  int _opt(TextEditingController c, String code) =>
      c.text.trim().isEmpty ? 0 : parseMoneyMinor(c.text, currency: code) ?? -1;

  Future<List<ReceiptView>> _candidates() {
    if (_receiptsFor != _on) {
      _receiptsFor = _on;
      _receipts = ref
          .read(invoicePaymentsProvider)
          .receipts(widget.invoice.id, _on);
    }
    return _receipts!;
  }

  void _pick(ReceiptView? r) => setState(() {
    _tx = r?.transactionId;
    if (r == null) return;
    _on = r.on;
    final code = widget.invoice.currency;
    final amount = formatMoney(
      Money(r.amountMinor, currency: r.currency),
      alwaysShowMinorUnits: true,
      withCurrency: false,
    );
    if (r.currency == code) {
      _receivedIn.clear();
      _received.clear();
      if (r.amountMinor != widget.invoice.outstandingMinor) {
        _full = false;
        _amount.text = amount;
      }
    } else {
      _receivedIn.text = r.currency;
      _received.text = amount;
    }
  });

  /// The rest after a part payment when it is exactly 5% of the invoice
  /// (mockup 08 A), offered as withholding; null otherwise.
  int? _fivePercent(int? paid) {
    final inv = widget.invoice;
    if (_full || paid == null || paid <= 0 || _wht.text.trim().isNotEmpty) {
      return null;
    }
    final five = (inv.totalMinor * 5 + 50) ~/ 100;
    return five > 0 && inv.outstandingMinor - paid == five ? five : null;
  }

  @override
  Widget build(BuildContext context) {
    final inv = widget.invoice;
    final code = inv.currency;
    final today = CalendarDate.local(ref.read(clockProvider)());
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
    final settles = valid ? paid + wht + charge : null;
    final left = settles == null ? null : inv.outstandingMinor - settles;
    return SheetBody(
      title: 'Record payment',
      subtitle:
          '${inv.number} · ${_money(inv.outstandingMinor, code)} outstanding',
      children: [
        DateField(
          key: const Key('pay-on'),
          label: 'Paid on',
          value: _on,
          firstDate: today.addDays(-3650),
          lastDate: today,
          onChanged: (d) => setState(() => _on = d ?? _on),
        ),
        const SizedBox(height: 12),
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
              labelText: 'Cash received',
              suffixText: code,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
        if (_fivePercent(paid) case final five?) ...[
          const SizedBox(height: 8),
          Text('Difference ${_money(five, code)} = exactly 5% of the invoice'),
          const SizedBox(height: 4),
          ActionChip(
            key: const Key('pay-wht-5'),
            label: const Text('Tax withheld (WHT 5%)'),
            onPressed: () => setState(
              () => _wht.text = formatMoney(
                Money(five, currency: code),
                alwaysShowMinorUnits: true,
                withCurrency: false,
              ),
            ),
          ),
          const Text('5% for resident professional fees: verify with KRA.'),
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
        if (wht > 0) ...[
          const SizedBox(height: 12),
          TextField(
            key: const Key('pay-certificate'),
            controller: _certificate,
            decoration: const InputDecoration(
              labelText: 'Certificate number (optional now)',
              hintText: 'Add later',
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'The tax withheld is a tax credit, not lost income. It counts '
            'against your income tax once the certificate arrives.',
          ),
        ],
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
        const SizedBox(height: 16),
        const LedgerCaps('Arrived in'),
        const SizedBox(height: 4),
        FutureBuilder<List<ReceiptView>>(
          future: _candidates(),
          builder: (context, snap) {
            final list = snap.data ?? const <ReceiptView>[];
            return RadioGroup<int>(
              groupValue: _tx ?? -1,
              onChanged: (v) => _pick(
                v == null || v < 0
                    ? null
                    : list.firstWhere((r) => r.transactionId == v),
              ),
              child: Column(
                children: [
                  for (final r in list.take(5))
                    RadioListTile<int>(
                      key: Key('pay-tx-${r.transactionId}'),
                      value: r.transactionId,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${_money(r.amountMinor, r.currency)} · '
                        '${shortDate(r.on)}',
                      ),
                      subtitle: Text([r.account, ?r.from].join(' · ')),
                    ),
                  const RadioListTile<int>(
                    key: Key('pay-tx-none'),
                    value: -1,
                    contentPadding: EdgeInsets.zero,
                    title: Text('Not in the app yet'),
                    subtitle: Text(
                      'I have evidence it was paid; match it later',
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        if (_tx == null) ...[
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
            'Kept as received and awaiting a match until you link the '
            'transaction. A client saying they paid is not a payment. '
            'Landed in another currency? Enter what landed and its code.',
          ),
        ],
        const SizedBox(height: 16),
        _Settlement(
          code: code,
          cash: paid != null && paid > 0 ? paid : null,
          withheld: wht > 0 ? wht : 0,
          charge: charge > 0 ? charge : 0,
          settles: settles,
          left: left,
        ),
        if (error != null) ...[const SizedBox(height: 8), ProblemNote(error!)],
        const SizedBox(height: 16),
        SaveButton(
          buttonKey: const Key('pay-save'),
          busy: busy,
          label: left == null || left == 0
              ? 'Save'
              : 'Save · ${_money(left, code)} left',
          onPressed: !valid
              ? null
              : () => run(
                  () => ref
                      .read(invoicePaymentsProvider)
                      .record(
                        inv.id,
                        on: _on,
                        paidMinor: paid,
                        withheldMinor: wht,
                        bankChargeMinor: charge,
                        transactionId: _tx,
                        receivedMinor: received,
                        receivedCurrency: other.isEmpty ? null : other,
                        requestId: _requestId,
                        certificate: wht > 0 ? _certificate.text : null,
                      ),
                ),
        ),
      ],
    );
  }
}

/// Cash, withholding and charge shown apart, and what they settle.
class _Settlement extends StatelessWidget {
  const _Settlement({
    required this.code,
    required this.cash,
    required this.withheld,
    required this.charge,
    required this.settles,
    required this.left,
  });

  final String code;
  final int? cash;
  final int withheld;
  final int charge;
  final int? settles;
  final int? left;

  @override
  Widget build(BuildContext context) {
    String m(int? v) => v == null ? '—' : _money(v, code);
    return Column(
      key: const Key('pay-settlement'),
      children: [
        LabelValueRow(label: 'Cash received', value: m(cash)),
        LabelValueRow(label: 'Tax withheld', value: m(withheld)),
        LabelValueRow(label: 'Bank charge', value: m(charge)),
        LabelValueRow(label: 'Settles', value: m(settles), strong: true),
        if (left != null && left! > 0)
          LabelValueRow(label: 'Still owed', value: m(left)),
      ],
    );
  }
}

/// Mark as forfeited (mockup 16 B, later): a reversible write-off of what
/// remains, on a day you choose, with a reason. Nothing is deleted.
class ForfeitSheet extends ConsumerWidget {
  const ForfeitSheet(this.invoice, {super.key});
  final InvoiceRowView invoice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inv = invoice;
    return DatedReasonSheet(
      keyPrefix: 'forfeit',
      title: 'Mark as forfeited',
      subtitle:
          'Remaining ${_money(inv.outstandingMinor, inv.currency)} on '
          '${inv.number}',
      dateLabel: 'Written off on',
      note:
          'Recorded as a write-off (bad debt). Overdue reminders stop. You '
          'can reverse it; nothing is deleted.',
      button: 'Forfeit',
      outlined: true,
      onSave: (on, reason) => ref
          .read(invoicePaymentsProvider)
          .forfeit(inv.id, on: on, reason: reason),
    );
  }
}

/// A dated action with a required reason: a write-off, or the reversal
/// of a payment or write-off (no earlier than [earliest]). Saves once;
/// a failure says so and can be tried again.
class DatedReasonSheet extends ConsumerStatefulWidget {
  const DatedReasonSheet({
    required this.keyPrefix,
    required this.title,
    required this.subtitle,
    required this.onSave,
    this.dateLabel = 'Reversed on',
    this.note = 'A reversal is added beside the original; nothing is deleted.',
    this.button = 'Reverse',
    this.outlined = false,
    this.earliest,
    super.key,
  });

  final String keyPrefix;
  final String title;
  final String subtitle;
  final String dateLabel;
  final String note;
  final String button;
  final bool outlined;
  final CalendarDate? earliest;
  final Future<void> Function(CalendarDate on, String reason) onSave;

  @override
  ConsumerState<DatedReasonSheet> createState() => _DatedReasonSheetState();
}

class _DatedReasonSheetState extends ConsumerState<DatedReasonSheet>
    with _Saving {
  final _reason = TextEditingController();
  late CalendarDate _on = CalendarDate.local(ref.read(clockProvider)());

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final today = CalendarDate.local(ref.read(clockProvider)());
    final k = widget.keyPrefix;
    return SheetBody(
      title: widget.title,
      subtitle: widget.subtitle,
      children: [
        DateField(
          key: Key('$k-on'),
          label: widget.dateLabel,
          value: _on,
          firstDate: widget.earliest ?? today.addDays(-3650),
          lastDate: today,
          onChanged: (d) => setState(() => _on = d ?? _on),
        ),
        const SizedBox(height: 12),
        TextField(
          key: Key('$k-reason'),
          controller: _reason,
          decoration: const InputDecoration(labelText: 'Reason'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Text(widget.note),
        if (error != null) ...[const SizedBox(height: 8), ProblemNote(error!)],
        const SizedBox(height: 16),
        SaveButton(
          buttonKey: Key('$k-save'),
          outlined: widget.outlined,
          busy: busy,
          label: widget.button,
          onPressed: _reason.text.trim().isEmpty
              ? null
              : () => run(() => widget.onSave(_on, _reason.text.trim())),
        ),
      ],
    );
  }
}

/// What a reminder for [r] says: its number, what is still owed, and when
/// it was due.
String invoiceReminder(InvoiceRowView r) {
  final due = r.dueOn;
  final when = due == null
      ? ''
      : r.status == InvoiceStatus.overdue
      ? ', which was due ${shortDate(due)}'
      : ', due ${shortDate(due)}';
  return 'Hello ${r.clientName}, a reminder that invoice ${r.number} has '
      '${_money(r.outstandingMinor, r.currency)} still owed$when. Thank you.';
}

/// The payment actions and history under an issued invoice.
class InvoicePaymentActions extends ConsumerWidget {
  const InvoicePaymentActions(this.invoiceId, {super.key});
  final int invoiceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final row = ref.watch(invoiceRowProvider(invoiceId)).value;
    if (row == null || row.number == null) return const SizedBox.shrink();
    final history = ref.watch(invoiceHistoryProvider(invoiceId)).value;
    final actions = ref.read(invoicePaymentsProvider);
    final code = row.currency;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(ledgerGutter, 18, ledgerGutter, 8),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final pay = SizedBox(
                height: Layout.minTouch,
                child: FilledButton(
                  key: const Key('invoice-pay'),
                  onPressed: () => showAppSheet<void>(
                    context: context,
                    builder: (_) => RecordPaymentSheet(row),
                  ),
                  child: const Text('Record payment', maxLines: 1),
                ),
              );
              final package = SizedBox(
                height: Layout.minTouch,
                child: OutlinedButton.icon(
                  key: const Key('invoice-package'),
                  onPressed: () =>
                      context.push(AppRoutes.consultingPackage(invoiceId)),
                  icon: const Icon(Icons.send_outlined, size: 18),
                  label: const Text('Invoice package', maxLines: 1),
                ),
              );
              if (row.outstandingMinor <= 0) return package;
              // Side by side only where both labels fit on one line at the
              // person's text size; else one above the other.
              final scale = MediaQuery.textScalerOf(context).scale(1);
              if (constraints.maxWidth < 400 * scale) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [pay, const SizedBox(height: 8), package],
                );
              }
              return Row(
                children: [
                  Expanded(child: pay),
                  const SizedBox(width: 8),
                  Expanded(child: package),
                ],
              );
            },
          ),
        ),
        if (row.outstandingMinor > 0) ...[
          const SizedBox(height: 6),
          // Late or part paid: a reminder to send from the phone.
          if (row.status == InvoiceStatus.overdue ||
              row.status == InvoiceStatus.partPaid) ...[
            LedgerRow(
              key: const Key('invoice-remind'),
              icon: Icons.send_outlined,
              title: 'Share a reminder',
              subtitle: '${_money(row.outstandingMinor, code)} still owed',
              onTap: () => shareReminder(ref, invoiceReminder(row)),
            ),
            const LedgerHair(indent: true),
          ],
          LedgerRow(
            key: const Key('invoice-forfeit'),
            icon: Icons.close,
            title: 'Mark as forfeited',
            subtitle: 'Keeps the invoice; it stops counting as owed',
            onTap: () => showAppSheet<void>(
              context: context,
              builder: (_) => ForfeitSheet(row),
            ),
          ),
        ],
        if (history != null &&
            (history.payments.isNotEmpty || history.writeOffs.isNotEmpty)) ...[
          const LedgerSection('History'),
          for (final p in history.payments)
            _HistoryCard(
              key: Key('payment-${p.partIds.first}'),
              title: 'Payment · ${shortDate(p.on)}',
              lines: [
                ('Cash received', _money(p.cashMinor, code)),
                if (p.receivedCurrency != null)
                  ('Landed', _money(p.receivedMinor!, p.receivedCurrency!)),
                if (p.withheldMinor > 0)
                  ('Tax withheld', _money(p.withheldMinor, code)),
                if (p.chargeMinor > 0)
                  ('Bank charge', _money(p.chargeMinor, code)),
                ('Settled', _money(p.settledMinor, code)),
              ],
              tag: p.reversed
                  ? 'Reversed ${shortDate(p.reversedOn!)}'
                  : p.linked
                  ? 'Matched'
                  : 'Awaiting match',
              tone: p.reversed || !p.linked ? Tone.warning : Tone.success,
              note: p.reason,
              reverseKey: Key('payment-reverse-${p.partIds.first}'),
              onReverse: p.reversed
                  ? null
                  : () => showAppSheet<void>(
                      context: context,
                      builder: (_) => DatedReasonSheet(
                        keyPrefix: 'reverse',
                        title: 'Reverse payment',
                        subtitle:
                            '${_money(p.settledMinor, code)} on '
                            '${shortDate(p.on)}',
                        earliest: p.on,
                        onSave: (on, reason) =>
                            actions.reversePayment(p, on: on, reason: reason),
                      ),
                    ),
            ),
          for (final p in history.payments)
            if (p.receivedCurrency != null && !p.reversed)
              SettlementPanel(p.cashId, on: p.on),
          for (final w in history.writeOffs)
            _HistoryCard(
              key: Key('writeoff-${w.id}'),
              title: 'Write-off · ${shortDate(w.on)}',
              lines: [('Written off', _money(w.amountMinor, code))],
              tag: w.reversedOn == null
                  ? 'Written off'
                  : 'Reversed ${shortDate(w.reversedOn!)}',
              tone: Tone.warning,
              note: w.reason,
              reverseKey: Key('writeoff-reverse-${w.id}'),
              onReverse: w.reversedOn != null
                  ? null
                  : () => showAppSheet<void>(
                      context: context,
                      builder: (_) => DatedReasonSheet(
                        keyPrefix: 'reverse',
                        title: 'Reverse write-off',
                        subtitle:
                            '${_money(w.amountMinor, code)} comes back as '
                            'owed',
                        earliest: w.on,
                        onSave: (on, reason) => actions.reverseWriteOff(
                          w.id,
                          on: on,
                          reason: reason,
                        ),
                      ),
                    ),
            ),
        ],
      ],
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({
    required this.title,
    required this.lines,
    required this.tag,
    required this.tone,
    required this.reverseKey,
    this.note,
    this.onReverse,
    super.key,
  });

  final String title;
  final List<(String, String)> lines;
  final String tag;
  final Tone tone;
  final String? note;
  final Key reverseKey;
  final VoidCallback? onReverse;

  @override
  Widget build(BuildContext context) {
    const inner = EdgeInsets.symmetric(horizontal: Layout.cardPadding);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        ledgerGutter - Layout.cardPadding,
        10,
        ledgerGutter - Layout.cardPadding,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: inner,
            child: BesideOrUnder(
              lead: Text(
                title,
                style: Theme.of(context).textTheme.bodyLarge!
                    .copyWith(fontWeight: FontWeight.w600),
              ),
              end: Tag(tag, tone: tone),
            ),
          ),
          for (final (label, value) in lines)
            LabelValueRow(label: label, value: value),
          if (note != null) Padding(padding: inner, child: Text(note!)),
          if (onReverse != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                key: reverseKey,
                onPressed: onReverse,
                child: const Text('Reverse'),
              ),
            ),
          const SizedBox(height: 6),
          const Padding(padding: inner, child: Divider(height: 1)),
        ],
      ),
    );
  }
}

/// Payment settlement (mockup 18 C): what landed, the settlement rate
/// derived from it, the invoice's saved rate and the realised FX, with the
/// statutory rate kept apart. Read from what was recorded; nothing here
/// changes the invoice.
class SettlementPanel extends ConsumerWidget {
  const SettlementPanel(this.paymentId, {required this.on, super.key});
  final int paymentId;
  final CalendarDate on;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settlementProvider(paymentId)).value;
    if (s == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final base = s.baseCurrency;
    final rate = s.settlementRate;
    final gain = s.gainMinor;
    final statutory = s.statutoryRate;
    String plain(int v, String c) => formatMoney(
      Money(v, currency: c),
      withCurrency: false,
      alwaysShowMinorUnits: true,
    );
    const inner = EdgeInsets.symmetric(horizontal: Layout.cardPadding);
    return Padding(
      key: Key('settlement-$paymentId'),
      padding: const EdgeInsets.fromLTRB(
        ledgerGutter - Layout.cardPadding,
        14,
        ledgerGutter - Layout.cardPadding,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: inner,
            child: LedgerCaps('Settlement · ${shortDate(on)}'),
          ),
          const SizedBox(height: 8),
          LabelValueRow(
            label: 'Invoice amount',
            value: _money(s.appliedMinor, s.invoiceCurrency),
          ),
          LabelValueRow(
            label: 'Received',
            value: _money(s.receivedMinor, s.receivedCurrency),
          ),
          if (rate != null)
            LabelValueRow(
              label: rate.enteredRate == null
                  ? 'Settlement rate'
                  : 'Settlement rate, yours',
              value:
                  '1 ${rate.fromCurrency} = '
                  '${rate.enteredRate ?? formatRateMicros(rate.rateMicros)} '
                  '${rate.toCurrency}',
            ),
          LabelValueRow(
            label: '$base at invoice rate · saved when issued',
            value: plain(s.atInvoiceRateMinor, base),
          ),
          if (s.inBaseMinor case final v?)
            LabelValueRow(label: '$base received', value: plain(v, base)),
          if (gain == null)
            const Padding(
              padding: inner,
              child: Text(
                'No rate to value this in your home currency yet, so no '
                'FX gain or loss is counted.',
              ),
            )
          else
            LabelValueRow(
              key: const Key('settlement-gain'),
              label: gain >= 0 ? 'Realised FX gain' : 'Realised FX loss',
              value: '${gain >= 0 ? '+ ' : '− '}${_money(gain.abs(), base)}',
              strong: true,
            ),
          const Padding(padding: inner, child: Divider(height: 24)),
          const Padding(
            padding: inner,
            child: LedgerCaps('Statutory rate (tax)'),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: inner,
            child: BesideOrUnder(
              gap: 8,
              lead: Text(
                statutory == null
                    ? 'Not recorded for this payment'
                    : '1 ${statutory.fromCurrency} = '
                          '${statutory.enteredRate ?? formatRateMicros(statutory.rateMicros)} '
                          '${statutory.toCurrency}',
              ),
              end: const Tag('Verify with KRA', tone: Tone.warning),
            ),
          ),
          const SizedBox(height: 4),
          Padding(
            padding: inner,
            child: Text(
              'Used for tax figures only. It does not change the invoice or '
              'the FX gain above.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Client, currency and period for the invoice list (mockup 07 B).
/// Returns the new filter, or null when dismissed.
Future<InvoiceFilter?> showInvoiceFilterSheet(
  BuildContext context,
  List<InvoiceRowView> rows,
  InvoiceFilter current,
) => showAppSheet<InvoiceFilter>(
  context: context,
  builder: (_) => _FilterSheet(rows: rows, current: current),
);

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.rows, required this.current});

  final List<InvoiceRowView> rows;
  final InvoiceFilter current;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late var _f = widget.current;

  @override
  Widget build(BuildContext context) {
    final clients = {for (final r in widget.rows) r.clientName}.toList()
      ..sort();
    final currencies = {for (final r in widget.rows) r.currency}.toList()
      ..sort();
    Widget chips<T>(
      String key,
      List<(T?, String)> options,
      T? selected,
      void Function(T?) pick,
    ) => Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (v, label) in options)
          ChoiceChip(
            key: Key('invoice-filter-$key-${v is Enum ? v.name : v ?? 'all'}'),
            label: Text(label),
            selected: selected == v,
            onSelected: (_) => setState(() => pick(v)),
          ),
      ],
    );
    return SheetBody(
      title: 'Filters',
      children: [
        const SectionLabel('CLIENT'),
        chips<String>(
          'client',
          [(null, 'All'), for (final c in clients) (c, c)],
          _f.client,
          (v) => _f = _f.copyWith(client: () => v),
        ),
        const SectionLabel('CURRENCY'),
        chips<String>(
          'currency',
          [(null, 'All'), for (final c in currencies) (c, c)],
          _f.currency,
          (v) => _f = _f.copyWith(currency: () => v),
        ),
        const SectionLabel('PERIOD'),
        chips<InvoicePeriod>(
          'period',
          const [
            (InvoicePeriod.all, 'All'),
            (InvoicePeriod.thisMonth, 'This month'),
            (InvoicePeriod.last3Months, 'Last 3 months'),
            (InvoicePeriod.thisYear, 'This year'),
          ],
          _f.period,
          (v) => _f = _f.copyWith(period: v ?? InvoicePeriod.all),
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: Layout.minTouch,
          child: FilledButton(
            key: const Key('invoice-filter-apply'),
            onPressed: () => Navigator.of(context).pop(_f),
            child: const Text('Show invoices'),
          ),
        ),
      ],
    );
  }
}
