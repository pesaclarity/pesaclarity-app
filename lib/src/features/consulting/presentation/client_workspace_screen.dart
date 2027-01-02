import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/consulting/kra_pin.dart';
import '../../../domain/time/date_formats.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/client_providers.dart';
import 'client_initials.dart';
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
          : _body(context, v),
    );
  }

  Widget _body(BuildContext context, ClientWorkspaceView v) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final lead = v.balances.firstOrNull;
    String open(int n) => '$n open invoice${n == 1 ? '' : 's'}';
    final shown = [
      for (final a in v.activity)
        if (_filter == null || a.kind == _filter) a,
    ];
    // Ledger lines run to the screen's edges, so the list has no side
    // padding; the rows keep the gutter themselves.
    return ListView(
      padding: EdgeInsets.only(bottom: Layout.listEnd(context)),
      children: [
        LedgerPadded(
          top: 8,
          Text(
            'Client since ${v.client.createdAt.year}',
            style: theme.textTheme.bodyMedium!.copyWith(
              color: colors.textMuted,
            ),
          ),
        ),
        // The one big figure: what the client owes in its first currency;
        // any other currency on its own line, never added in.
        KeyedSubtree(
          key: lead == null ? null : Key('client-balance-${lead.currency}'),
          child: LedgerHero(
            label: 'Outstanding',
            minor: lead?.owedMinor ?? 0,
            currency: lead?.currency ?? v.client.defaultCurrency,
            caption: lead == null ? 'Nothing owed' : open(lead.open),
          ),
        ),
        for (final b in v.balances.skip(1))
          LedgerRow(
            key: Key('client-balance-${b.currency}'),
            title: b.currency,
            subtitle: open(b.open),
            value: moneyText(b.owedMinor, b.currency),
          ),
        const LedgerNote(
          'Each currency is shown on its own. Nothing is converted.',
        ),
        for (final s in v.duplicates) _Duplicate(s, other: _other(s)),
        LedgerSection('Engagements', note: '${v.engagements.length}'),
        ...ledgerLines(indent: true, [
          for (final e in v.engagements)
            LedgerRow(
              key: Key('client-engagement-${e.id}'),
              icon: Icons.work_outline,
              title: e.name,
              subtitle: 'Engagement · ${e.currency}',
              onTap: () => context.push(AppRoutes.consultingEngagement(e.id)),
            ),
          LedgerRow(
            key: const Key('client-new-engagement'),
            icon: Icons.add,
            title: 'Create engagement',
            chevron: false,
            onTap: () =>
                context.push(AppRoutes.consultingNewEngagement(v.client.id)),
          ),
        ]),
        const LedgerSection('Billing'),
        ...ledgerLines(indent: true, [
          LedgerRow(
            icon: Icons.receipt_long_outlined,
            title: 'Invoices',
            subtitle: '${v.invoices} · ${v.openInvoices} open',
            onTap: () => context.push(AppRoutes.consultingInvoices),
          ),
          LedgerRow(
            key: const Key('client-hours'),
            icon: Icons.timer_outlined,
            title: 'Hours',
            subtitle: '${hoursOf(v.unbilledMinutes)} h unbilled',
            onTap: () =>
                context.push(AppRoutes.consultingToInvoice(v.client.id)),
          ),
          LedgerRow(
            icon: Icons.payments_outlined,
            title: 'Payments',
            subtitle: '${v.payments}',
          ),
        ]),
        if (v.profit.isNotEmpty) ...[
          const LedgerSection('Profit'),
          Column(
            key: const Key('client-profit'),
            children: ledgerLines([
              for (final p in v.profit.entries)
                LedgerRow(
                  title: p.key,
                  subtitle: 'Invoiced less costs not recharged',
                  value: moneyText(p.value, p.key),
                ),
            ]),
          ),
        ],
        const LedgerSection('Details'),
        _KraPin(clientId: v.client.id, pin: v.client.kraPin),
        const LedgerSection('Activity'),
        LedgerPadded(
          bottom: 4,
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
        ),
        ...ledgerLines([
          for (final a in shown)
            LedgerRow(
              title: a.title,
              subtitle: '${shortDate(a.day)} · ${a.detail}',
              value: a.amount,
            ),
        ]),
        if (v.activity.isEmpty) const LedgerNote('No activity yet.'),
      ],
    );
  }

  ClientRow _other(DuplicateSuggestion s) =>
      s.keep.id == widget.clientId ? s.merge : s.keep;
}

/// A possible duplicate, suggested only: open the merge review, or say
/// they are not the same.
class _Duplicate extends ConsumerWidget {
  const _Duplicate(this.s, {required this.other});

  final DuplicateSuggestion s;
  final ClientRow other;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    key: Key('client-duplicate-${other.id}'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const LedgerHair(),
      LedgerRow(
        icon: Icons.call_merge,
        tone: PesaColors.of(context).warning,
        title: 'Possible duplicate',
        subtitle:
            '"${other.name}" looks like this client '
            '(${s.reasons.join(', ')}).',
      ),
      LedgerPadded(
        bottom: 8,
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 50),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: Key('client-review-${other.id}'),
                onPressed: () => context.push(
                  AppRoutes.consultingMerge(s.keep.id, s.merge.id),
                ),
                child: const Text('Review'),
              ),
              OutlinedButton(
                key: Key('client-apart-${other.id}'),
                onPressed: () => ref
                    .read(clientActionsProvider)
                    .keepApart(s.keep.id, s.merge.id),
                child: const Text('Not the same'),
              ),
            ],
          ),
        ),
      ),
      const LedgerHair(),
    ],
  );
}

/// The client's KRA PIN, shown masked, with a way to add or change it.
class _KraPin extends ConsumerWidget {
  const _KraPin({required this.clientId, required this.pin});

  final int clientId;
  final String? pin;

  @override
  Widget build(BuildContext context, WidgetRef ref) => LedgerRow(
    key: const Key('client-kra-pin'),
    icon: Icons.badge_outlined,
    title: pin == null ? 'No KRA PIN' : 'PIN ${maskedKraPin(pin!)}',
    subtitle: 'Shown on invoices. Verify the PIN with KRA.',
    trailing: TextButton(
      key: const Key('client-kra-pin-edit'),
      onPressed: () => _edit(context, ref),
      child: Text(pin == null ? 'Add' : 'Change'),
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
              padding: EdgeInsets.only(bottom: Layout.listEnd(context)),
              children: [
                const LedgerNote('Nothing moves until you confirm.'),
                const LedgerSection('Keep'),
                LedgerRow(
                  leading: ClientInitials(kept.client.name),
                  title: kept.client.name,
                  subtitle: _pinLine(kept),
                ),
                const LedgerSection('Merge into it'),
                LedgerRow(
                  leading: ClientInitials(merged.client.name),
                  title: merged.client.name,
                  subtitle: _pinLine(merged),
                ),
                const LedgerSection('What will happen'),
                LedgerPadded(
                  top: 4,
                  Text(
                    key: const Key('merge-impact'),
                    impact.isEmpty
                        ? 'No records move; ${merged.client.name} is archived.'
                        : '${[for (final MapEntry(key: t, value: n) in impact.entries) '$n ${t.replaceAll('_', ' ')}'].join(', ')} '
                              'move to ${kept.client.name}. Invoice numbers '
                              'and amounts stay the same. You can undo for '
                              '$mergeUndoDays days.',
                  ),
                ),
                LedgerPadded(
                  top: 24,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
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
                ),
              ],
            ),
    );
  }

  static String _pinLine(ClientWorkspaceView v) =>
      '${v.client.kraPin == null ? 'No PIN' : 'PIN ${maskedKraPin(v.client.kraPin!)}'}'
      ' · ${v.invoices} invoices';
}
