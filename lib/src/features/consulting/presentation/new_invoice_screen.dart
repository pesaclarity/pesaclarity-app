import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/clock.dart';
import '../../../domain/hours/hours.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_formats.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/billing_providers.dart';
import '../application/timesheet_providers.dart';
import 'ledger_parts.dart';
import 'time_entry_sheet.dart' show ClientPicker;

/// A new invoice (mockup 12 A): a client and a period, what was found to
/// bill in it, then one draft with fees, one reimbursement line and the
/// KES reference, reviewed before it is issued.
class NewInvoiceScreen extends ConsumerStatefulWidget {
  const NewInvoiceScreen({this.clientId, super.key});

  final int? clientId;

  @override
  ConsumerState<NewInvoiceScreen> createState() => _NewInvoiceScreenState();
}

enum _Period { thisMonth, lastMonth, custom }

class _NewInvoiceScreenState extends ConsumerState<NewInvoiceScreen> {
  late int? _client = widget.clientId;
  _Period _period = _Period.lastMonth;
  CalendarDate? _from;
  CalendarDate? _to;
  bool _busy = false;

  static CalendarDate _first(YearMonth m) => CalendarDate(m.year, m.month, 1);

  ({CalendarDate from, CalendarDate to}) _range(CalendarDate today) {
    final m = YearMonth(today.year, today.month);
    final last = YearMonth(today.year, today.month - 1);
    return switch (_period) {
      _Period.thisMonth => (
        from: _first(m),
        to: _first(YearMonth(m.year, m.month + 1)).addDays(-1),
      ),
      _Period.lastMonth => (from: _first(last), to: _first(m).addDays(-1)),
      _Period.custom => (from: _from ?? _first(m), to: _to ?? today),
    };
  }

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall!
        .copyWith(color: PesaColors.of(context).textMuted);
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final clients = ref.watch(consultingClientsProvider).value;
    final client = _client ?? clients?.firstOrNull?.id;
    final range = _range(today);
    final found = client == null
        ? null
        : ref
              .watch(
                foundToBillProvider((
                  client: client,
                  from: range.from,
                  to: range.to,
                )),
              )
              .value;
    final m = YearMonth(today.year, today.month);
    final last = YearMonth(today.year, today.month - 1);
    final nothing =
        found == null || (found.entries == 0 && found.expenses == 0);
    return Scaffold(
      appBar: AppBar(title: const Text('New invoice')),
      body: clients == null
          ? const LoadingView()
          : clients.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(Layout.gutter),
              child: EmptyNote('Add a client first.'),
            )
          : ListView(
              padding: ledgerList(context, top: 0),
              children: [
                const LedgerSection('Client'),
                LedgerPadded(
                  top: 8,
                  ClientPicker(
                    key: const Key('new-invoice-client'),
                    clients: clients,
                    value: client,
                    onChanged: (v) => setState(() => _client = v),
                  ),
                ),
                const LedgerSection('Period'),
                LedgerPadded(
                  top: 8,
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final (p, label) in [
                        (_Period.thisMonth, '${monthName(m)} ${m.year}'),
                        (_Period.lastMonth, '${monthName(last)} ${last.year}'),
                        (_Period.custom, 'Custom'),
                      ])
                        ChoiceChip(
                          key: Key('new-invoice-${p.name}'),
                          label: Text(label),
                          selected: _period == p,
                          onSelected: (_) => setState(() => _period = p),
                        ),
                    ],
                  ),
                ),
                if (_period == _Period.custom) ...[
                  LedgerPadded(
                    top: 12,
                    DateField(
                      label: 'From',
                      value: range.from,
                      firstDate: CalendarDate(today.year - 3, 1, 1),
                      lastDate: today,
                      onChanged: (d) => setState(() => _from = d),
                    ),
                  ),
                  LedgerPadded(
                    top: 12,
                    DateField(
                      label: 'To',
                      value: range.to,
                      firstDate: range.from,
                      lastDate: today,
                      onChanged: (d) => setState(() => _to = d),
                    ),
                  ),
                ],
                LedgerPadded(
                  top: 10,
                  Text(
                    '${shortDate(range.from)} – ${shortDate(range.to)} '
                    '${range.to.year}',
                    style: muted,
                  ),
                ),
                if (found != null) ...[
                  const LedgerSection('Found'),
                  LedgerFigures([
                    LabelValueRow(
                      label: 'Billable time',
                      detail: '${found.entries} entries',
                      value: '${hoursText(found.billableMinutes)} h',
                    ),
                    LabelValueRow(
                      label: 'Reimbursable expenses',
                      detail: '${found.expenses} approved',
                      value: found.expensesByCurrency.isEmpty
                          ? '0'
                          : [
                              for (final MapEntry(key: c, value: v)
                                  in found.expensesByCurrency.entries)
                                formatMoney(
                                  Money(v, currency: c),
                                  alwaysShowMinorUnits: true,
                                ),
                            ].join(' + '),
                    ),
                    LabelValueRow(
                      label: 'Already billed',
                      detail: 'skipped',
                      value: '${found.alreadyBilled}',
                    ),
                  ]),
                ],
                LedgerPadded(
                  top: 8,
                  Text(
                    'Saved as a draft. Outstanding changes only when you issue it.',
                    style: muted.copyWith(height: 1.5),
                  ),
                ),
                LedgerPadded(
                  top: 16,
                  SizedBox(
                    width: double.infinity,
                    height: Layout.minTouch,
                    child: FilledButton(
                      key: const Key('new-invoice-build'),
                      onPressed: nothing || _busy || client == null
                          ? null
                          : () async {
                              setState(() => _busy = true);
                              final id = await ref
                                  .read(billingActionsProvider)
                                  .buildDraft((
                                    client: client,
                                    from: range.from,
                                    to: range.to,
                                  ));
                              if (!context.mounted) return;
                              setState(() => _busy = false);
                              await context.push(
                                AppRoutes.consultingInvoice(id),
                              );
                            },
                      child: const Text('Build draft', maxLines: 1),
                    ),
                  ),
                ),
                if (found != null && nothing)
                  LedgerPadded(
                    top: 8,
                    Text(
                      'Nothing to bill in this period.',
                      textAlign: TextAlign.center,
                      style: muted,
                    ),
                  ),
              ],
            ),
    );
  }
}
