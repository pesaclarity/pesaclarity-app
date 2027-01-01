import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_formats.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/client_providers.dart';
import 'ledger_parts.dart';

/// Invoice preparation (mockup 07 A): pick a client's unbilled hours and
/// approved expenses. Preview makes a draft with no number; the draft
/// screen shows it exactly and issues it in one step that numbers it and
/// locks what was picked, or does nothing at all.
class TimeToInvoiceScreen extends ConsumerStatefulWidget {
  const TimeToInvoiceScreen({required this.clientId, this.picked, super.key});

  final int clientId;

  /// Entries picked already (from the timesheet); all when null.
  final Set<int>? picked;

  @override
  ConsumerState<TimeToInvoiceScreen> createState() =>
      _TimeToInvoiceScreenState();
}

class _TimeToInvoiceScreenState extends ConsumerState<TimeToInvoiceScreen> {
  Set<int>? _entries;
  Set<int>? _expenses;
  bool _busy = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(toBillProvider(widget.clientId));
    final v = loaded.value;
    final client = ref.watch(clientWorkspaceProvider(widget.clientId)).value;
    if (v != null) {
      _entries ??= {
        for (final h in v.entries)
          if (widget.picked == null || widget.picked!.contains(h.id)) h.id,
      };
      _expenses ??= widget.picked == null
          ? {for (final x in v.expenses) x.id}
          : {};
    }
    final entries = _entries ?? {};
    final expenses = _expenses ?? {};
    var minutes = 0;
    for (final h in v?.entries ?? const <ClientHourEntry>[]) {
      if (entries.contains(h.id)) minutes += h.minutes;
    }
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall!.copyWith(
      color: PesaColors.of(context).textMuted,
    );
    Widget pick({
      required Key key,
      required bool on,
      required ValueChanged<bool> onChanged,
      required String title,
      required String subtitle,
      required String value,
    }) => CheckboxListTile(
      key: key,
      value: on,
      onChanged: (v) => onChanged(v!),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: const EdgeInsetsDirectional.only(
        start: ledgerGutter - 4,
        end: ledgerGutter,
      ),
      minVerticalPadding: 10,
      title: Text(
        title,
        style: theme.textTheme.bodyLarge!.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(subtitle, style: muted),
      secondary: FigureText(
        value,
        style: AppTypography.rowAmount(theme.colorScheme.onSurface),
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Invoice preparation')),
      body: v == null
          ? const LoadingView()
          : ListView(
              padding: ledgerList(context),
              children: [
                if (client != null)
                  LedgerPadded(Text(client.client.name, style: muted)),
                LedgerSection(
                  'Not billed',
                  note: v.entries.isEmpty ? null : '${v.entries.length}',
                ),
                if (v.entries.isEmpty)
                  const LedgerPadded(EmptyNote('No unbilled hours.')),
                for (final (i, h) in v.entries.indexed) ...[
                  if (i > 0) const LedgerHair(),
                  pick(
                    key: Key('to-invoice-entry-${h.id}'),
                    on: entries.contains(h.id),
                    onChanged: (on) => setState(
                      () => on ? entries.add(h.id) : entries.remove(h.id),
                    ),
                    title: h.task ?? h.what,
                    subtitle: shortDate(CalendarDate.local(h.day)),
                    value: '${hoursOf(h.minutes)} h',
                  ),
                ],
                LedgerSection(
                  'Expenses',
                  note: v.expenses.isEmpty ? null : '${v.expenses.length}',
                ),
                if (v.expenses.isEmpty)
                  const LedgerPadded(
                    EmptyNote('No approved expenses to recharge.'),
                  ),
                for (final (i, x) in v.expenses.indexed) ...[
                  if (i > 0) const LedgerHair(),
                  pick(
                    key: Key('to-invoice-expense-${x.id}'),
                    on: expenses.contains(x.id),
                    onChanged: (on) => setState(
                      () => on ? expenses.add(x.id) : expenses.remove(x.id),
                    ),
                    title: x.supplier,
                    subtitle:
                        'Original ${moneyText(x.amountMinor, x.currency)}',
                    value: moneyText(x.reimbursedMinor!, x.reimbursedCurrency!),
                  ),
                ],
                const SizedBox(height: 14),
                LedgerFigures([
                  LabelValueRow(
                    label: 'Time',
                    value: '${hoursOf(minutes)} h',
                    strong: expenses.isEmpty,
                  ),
                  if (expenses.isNotEmpty)
                    LabelValueRow(
                      label: 'Expenses',
                      value: '${expenses.length}',
                    ),
                ]),
                if (_error != null) LedgerPadded(ProblemNote(_error!)),
                LedgerPadded(
                  top: 8,
                  Text(
                    'The preview is a draft with no number. Issuing gives it '
                    'the next number and marks what was picked as billed; if '
                    'anything fails, nothing is saved and no number is used.',
                    style: muted.copyWith(height: 1.5),
                  ),
                ),
                LedgerPadded(
                  top: 16,
                  SizedBox(
                    height: Layout.minTouch,
                    child: FilledButton(
                      key: const Key('to-invoice-preview'),
                      onPressed: _busy || entries.isEmpty && expenses.isEmpty
                          ? null
                          : () => _preview(v),
                      child: Text(
                        'Preview · ${hoursOf(minutes)} h'
                        '${expenses.isEmpty ? '' : ' + ${expenses.length} expense${expenses.length == 1 ? '' : 's'}'}',
                        maxLines: 1,
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Future<void> _preview(ToBill v) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final id = await ref
          .read(clientActionsProvider)
          .draftOf(
            widget.clientId,
            entries: [
              for (final h in v.entries)
                if (_entries!.contains(h.id)) h,
            ],
            expenses: [
              for (final x in v.expenses)
                if (_expenses!.contains(x.id)) x,
            ],
          );
      if (!mounted) return;
      setState(() => _busy = false);
      await context.push(AppRoutes.consultingInvoice(id));
    } on StateError catch (e) {
      setState(() {
        _busy = false;
        _error = e.message.startsWith('One invoice has one currency')
            ? 'Pick items in one currency: one invoice has one currency.'
            : 'The draft could not be made.';
      });
    }
  }
}
