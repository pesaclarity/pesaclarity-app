import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/consulting/kra_pin.dart';
import '../../../domain/time/date_formats.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../application/client_providers.dart';
import 'clients_list_screen.dart';

/// A client's workspace (mockup 05): one stable record with its KRA PIN,
/// what it owes per currency, engagements, invoices, hours and payments,
/// possible duplicates (suggested only) and all activity.
class ClientWorkspaceScreen extends ConsumerStatefulWidget {
  const ClientWorkspaceScreen({required this.clientId, super.key});

  final int clientId;

  @override
  ConsumerState<ClientWorkspaceScreen> createState() =>
      _ClientWorkspaceScreenState();
}

class _ClientWorkspaceScreenState extends ConsumerState<ClientWorkspaceScreen> {
  String? _filter;

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(clientWorkspaceProvider(widget.clientId));
    final v = loaded.value;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(v?.client.name ?? 'Client'),
        actions: [
          if (v != null) ...[
            TextButton(
              key: const Key('client-edit'),
              onPressed: () => showClientForm(context, client: v.client),
              child: const Text('Edit'),
            ),
            TextButton(
              key: const Key('client-archive'),
              onPressed: () => archiveClient(
                ref,
                v.client.id,
                restore: v.client.archivedAt != null,
              ),
              child: Text(v.client.archivedAt == null ? 'Archive' : 'Restore'),
            ),
          ],
        ],
      ),
      body: v == null
          ? loaded.hasError
                ? ErrorView(
                    'This client could not load.',
                    onRetry: () => ref.invalidate(clientWorkspaceProvider),
                  )
                : const LoadingView()
          : ListView(
              padding: Layout.screenList(context),
              children: [
                Text(
                  'Client since ${v.client.createdAt.year}',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                _KraPin(clientId: v.client.id, pin: v.client.kraPin),
                for (final s in v.duplicates)
                  Card(
                    key: Key('client-duplicate-${_other(s).id}'),
                    child: Padding(
                      padding: const EdgeInsets.all(Layout.cardPadding),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Possible duplicate: "${_other(s).name}" '
                            'looks like this client '
                            '(${s.reasons.join(', ')}).',
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton(
                                key: Key('client-review-${_other(s).id}'),
                                onPressed: () => context.push(
                                  AppRoutes.consultingMerge(
                                    s.keep.id,
                                    s.merge.id,
                                  ),
                                ),
                                child: const Text('Review'),
                              ),
                              OutlinedButton(
                                key: Key('client-apart-${_other(s).id}'),
                                onPressed: () => ref
                                    .read(clientActionsProvider)
                                    .keepApart(s.keep.id, s.merge.id),
                                child: const Text('Not the same'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                const SectionTitle('Balance'),
                Card(
                  child: Column(
                    children: [
                      if (v.balances.isEmpty)
                        const ListTile(title: Text('Nothing owed')),
                      for (final b in v.balances)
                        Padding(
                          key: Key('client-balance-${b.currency}'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: Layout.cardPadding,
                          ),
                          child: LabelValueRow(
                            label: b.currency,
                            detail:
                                '${b.open} open invoice${b.open == 1 ? '' : 's'}',
                            value: moneyText(b.owedMinor, b.currency),
                          ),
                        ),
                    ],
                  ),
                ),
                const Notice(
                  'Each currency is shown on its own. Nothing is converted.',
                ),
                if (v.profit.isNotEmpty) ...[
                  const SectionTitle('Profitability'),
                  Card(
                    key: const Key('client-profit'),
                    child: Column(
                      children: [
                        for (final p in v.profit.entries)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Layout.cardPadding,
                            ),
                            child: LabelValueRow(
                              label: p.key,
                              detail: 'Invoiced less costs not recharged',
                              value: moneyText(p.value, p.key),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      for (final e in v.engagements)
                        ListTile(
                          key: Key('client-engagement-${e.id}'),
                          title: Text(e.name),
                          subtitle: Text('Engagement · ${e.currency}'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context.push(
                            AppRoutes.consultingEngagement(e.id),
                          ),
                        ),
                      ListTile(
                        key: const Key('client-new-engagement'),
                        leading: const Icon(Icons.add),
                        title: const Text('New engagement'),
                        onTap: () => context.push(
                          AppRoutes.consultingNewEngagement(v.client.id),
                        ),
                      ),
                      ListTile(
                        title: const Text('Invoices'),
                        subtitle: Text(
                          '${v.invoices} · ${v.openInvoices} open',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push(AppRoutes.consultingInvoices),
                      ),
                      ListTile(
                        key: const Key('client-hours'),
                        title: const Text('Hours'),
                        subtitle: Text(
                          '${hoursOf(v.unbilledMinutes)} h unbilled',
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push(
                          AppRoutes.consultingToInvoice(v.client.id),
                        ),
                      ),
                      ListTile(
                        title: const Text('Payments'),
                        subtitle: Text('${v.payments}'),
                      ),
                    ],
                  ),
                ),
                const SectionTitle('Activity'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (k, label) in [
                      (null, 'All'),
                      ('invoice', 'Invoices'),
                      ('payment', 'Payments'),
                      ('hours', 'Hours'),
                    ])
                      ChoiceChip(
                        key: Key('client-filter-${k ?? 'all'}'),
                        label: Text(label),
                        selected: _filter == k,
                        onSelected: (_) => setState(() => _filter = k),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final a in v.activity)
                  if (_filter == null || a.kind == _filter)
                    LabelValueRow(
                      label: a.title,
                      detail: '${shortDate(a.day)} · ${a.detail}',
                      value: a.amount ?? '',
                    ),
                if (v.activity.isEmpty) const EmptyNote('No activity yet.'),
              ],
            ),
    );
  }

  ClientRow _other(DuplicateSuggestion s) =>
      s.keep.id == widget.clientId ? s.merge : s.keep;
}

/// The client's KRA PIN, shown masked, with a way to add or change it.
class _KraPin extends ConsumerWidget {
  const _KraPin({required this.clientId, required this.pin});

  final int clientId;
  final String? pin;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
    key: const Key('client-kra-pin'),
    child: ListTile(
      title: Text(pin == null ? 'No KRA PIN' : 'PIN ${maskedKraPin(pin!)}'),
      subtitle: const Text('Shown on invoices. Verify the PIN with KRA.'),
      trailing: TextButton(
        key: const Key('client-kra-pin-edit'),
        onPressed: () => _edit(context, ref),
        child: Text(pin == null ? 'Add' : 'Change'),
      ),
    ),
  );

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final value = await showDialog<String>(
      context: context,
      builder: (context) => _PinDialog(initial: pin),
    );
    if (value == null) return;
    await ref.read(clientActionsProvider).setKraPin(clientId, value);
  }
}

class _PinDialog extends ConsumerStatefulWidget {
  const _PinDialog({this.initial});
  final String? initial;

  @override
  ConsumerState<_PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends ConsumerState<_PinDialog> {
  late final _text = TextEditingController(text: widget.initial);
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    final v = _text.text.trim().toUpperCase().replaceAll(' ', '');
    if (v.isNotEmpty && !isKraPinShape(v)) {
      setState(() => _error = 'A or P, nine digits and a letter');
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('KRA PIN'),
    content: TextField(
      key: const Key('client-kra-pin-field'),
      controller: _text,
      textCapitalization: TextCapitalization.characters,
      decoration: InputDecoration(
        labelText: 'PIN',
        helperText: 'Leave empty to remove it',
        errorText: _error,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const Key('client-kra-pin-save'),
        onPressed: _save,
        child: const Text('Save'),
      ),
    ],
  );
}

/// Merge review (mockup 05 B): what is kept, what merges into it, why,
/// and what will move. Nothing moves until the person confirms; the
/// merge can be undone for 30 days.
class MergeReviewScreen extends ConsumerWidget {
  const MergeReviewScreen({
    required this.keptId,
    required this.mergedId,
    super.key,
  });

  final int keptId;
  final int mergedId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kept = ref.watch(clientWorkspaceProvider(keptId)).value;
    final merged = ref.watch(clientWorkspaceProvider(mergedId)).value;
    final impact = ref.watch(mergeImpactProvider(mergedId)).value;
    return Scaffold(
      appBar: AppBar(title: const Text('Merge clients?')),
      body: kept == null || merged == null || impact == null
          ? const LoadingView()
          : ListView(
              padding: Layout.screenList(context),
              children: [
                const Text('Nothing moves until you confirm.'),
                const SectionTitle('Keep'),
                Card(
                  child: ListTile(
                    title: Text(kept.client.name),
                    subtitle: Text(_pinLine(kept)),
                  ),
                ),
                const SectionTitle('Merge into it'),
                Card(
                  child: ListTile(
                    title: Text(merged.client.name),
                    subtitle: Text(_pinLine(merged)),
                  ),
                ),
                const SectionTitle('What will happen'),
                Text(
                  key: const Key('merge-impact'),
                  impact.isEmpty
                      ? 'No records move; ${merged.client.name} is archived.'
                      : '${[for (final MapEntry(key: t, value: n) in impact.entries) '$n ${t.replaceAll('_', ' ')}'].join(', ')} '
                            'move to ${kept.client.name}. Invoice numbers '
                            'and amounts stay the same. You can undo for '
                            '$mergeUndoDays days.',
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('merge-confirm'),
                  onPressed: () async {
                    await ref
                        .read(clientActionsProvider)
                        .merge(keptId: keptId, mergedId: mergedId);
                    if (context.mounted) context.pop();
                  },
                  child: Text('Merge into ${kept.client.name}'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    await ref
                        .read(clientActionsProvider)
                        .keepApart(keptId, mergedId);
                    if (context.mounted) context.pop();
                  },
                  child: const Text('Not the same client'),
                ),
              ],
            ),
    );
  }

  static String _pinLine(ClientWorkspaceView v) =>
      '${v.client.kraPin == null ? 'No PIN' : 'PIN ${maskedKraPin(v.client.kraPin!)}'}'
      ' · ${v.invoices} invoices';
}
