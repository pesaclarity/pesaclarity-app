import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_formats.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../application/client_providers.dart';

/// Time to invoice (mockup 07 A): pick a client's unbilled hours and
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
    return Scaffold(
      appBar: AppBar(title: const Text('New invoice')),
      body: v == null
          ? const LoadingView()
          : ListView(
              padding: Layout.screenList(context),
              children: [
                if (client != null) Text(client.client.name),
                const SectionTitle('Hours'),
                if (v.entries.isEmpty) const EmptyNote('No unbilled hours.'),
                for (final h in v.entries)
                  CheckboxListTile(
                    key: Key('to-invoice-entry-${h.id}'),
                    value: entries.contains(h.id),
                    onChanged: (on) => setState(
                      () => on! ? entries.add(h.id) : entries.remove(h.id),
                    ),
                    title: Text(
                      '${shortDate(CalendarDate.local(h.day))} · '
                      '${h.task ?? h.what}',
                    ),
                    secondary: Text('${hoursOf(h.minutes)} h'),
                  ),
                const SectionTitle('Expenses'),
                if (v.expenses.isEmpty)
                  const EmptyNote('No approved expenses to recharge.'),
                for (final x in v.expenses)
                  CheckboxListTile(
                    key: Key('to-invoice-expense-${x.id}'),
                    value: expenses.contains(x.id),
                    onChanged: (on) => setState(
                      () => on! ? expenses.add(x.id) : expenses.remove(x.id),
                    ),
                    title: Text(x.supplier),
                    subtitle: Text(
                      'Original ${moneyText(x.amountMinor, x.currency)}',
                    ),
                    secondary: Text(
                      moneyText(x.reimbursedMinor!, x.reimbursedCurrency!),
                    ),
                  ),
                if (_error != null) ProblemNote(_error!),
                const SizedBox(height: 16),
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
                const SizedBox(height: 8),
                const Text(
                  'The preview is a draft with no number. Issuing gives it '
                  'the next number and marks what was picked as billed; if '
                  'anything fails, nothing is saved and no number is used.',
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
