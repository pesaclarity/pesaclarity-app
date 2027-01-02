import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_sheet_parts.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../../shared/widgets/search_decoration.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/client_providers.dart';
import 'client_initials.dart';

String _money(int minor, String code) =>
    formatMoney(Money(minor, currency: code), alwaysShowMinorUnits: true);

/// The Clients tab of a consulting space (Ledger): search, then a line
/// for each client in use (or archived) with what they owe at the end, and
/// New client at the top. A client needs no sale or invoice.
class ClientsListScreen extends ConsumerStatefulWidget {
  const ClientsListScreen({this.asTab = false, super.key});

  /// Shown as a consulting space's Clients tab.
  final bool asTab;

  @override
  ConsumerState<ClientsListScreen> createState() => _ClientsListState();
}

class _ClientsListState extends ConsumerState<ClientsListScreen> {
  var _query = '';
  var _archived = false;

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(clientListProvider(_archived));
    final archivedCount =
        ref.watch(clientListProvider(true)).value?.length ?? 0;
    final q = _query.trim().toLowerCase();
    final items = [
      for (final i in loaded.value ?? const <ClientListItem>[])
        if (q.isEmpty ||
            i.client.name.toLowerCase().contains(q) ||
            (i.client.kraPin?.toLowerCase().contains(q) ?? false) ||
            (i.client.email?.toLowerCase().contains(q) ?? false))
          i,
    ];
    final title = _archived ? 'Archived clients' : 'Clients';
    final actions = [
      if (!_archived)
        IconButton(
          key: const Key('clients-new'),
          tooltip: 'Create client',
          icon: const Icon(Icons.add),
          onPressed: () => showClientForm(context),
        ),
    ];
    Widget gutter(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
      child: child,
    );
    final children = [
      Padding(
        padding: const EdgeInsets.fromLTRB(ledgerGutter, 8, ledgerGutter, 6),
        child: TextField(
          key: const Key('clients-search'),
          decoration: searchDecoration(context, hint: 'Search clients'),
          onChanged: (v) => setState(() => _query = v),
        ),
      ),
      if (loaded.hasError && !loaded.hasValue)
        gutter(
          ErrorView(
            'Clients could not load.',
            onRetry: () => ref.invalidate(clientListProvider),
          ),
        )
      else if (!loaded.hasValue)
        const LoadingView(inList: true)
      else if (items.isEmpty && q.isEmpty && !_archived)
        EmptyAction(
          icon: Icons.people_outline,
          title: 'No clients yet',
          line: 'Clients you bill.',
          action: 'Create client',
          actionKey: const Key('clients-empty-new'),
          onAction: () => showClientForm(context),
        )
      else if (items.isEmpty)
        gutter(
          EmptyNote(
            q.isNotEmpty ? 'No client matches.' : 'No archived clients.',
          ),
        )
      else
        for (final (n, i) in items.indexed) ...[
          if (n > 0) const LedgerHair(indent: true),
          _ClientTile(i, archived: _archived),
        ],
      const LedgerHair(),
      LedgerRow(
        key: const Key('clients-show-archived'),
        icon: _archived ? Icons.people_outline : Icons.archive_outlined,
        title: _archived
            ? 'Clients in use'
            : 'Archived clients ($archivedCount)',
        onTap: () => setState(() => _archived = !_archived),
      ),
      const LedgerHair(),
      Padding(
        padding: const EdgeInsets.fromLTRB(ledgerGutter, 20, ledgerGutter, 8),
        child: Text(
          'What a client owes is in the currency you bill them in. '
          'Currencies are never added together.',
          style: Theme.of(context).textTheme.bodySmall!
              .copyWith(color: PesaColors.of(context).textMuted),
        ),
      ),
    ];
    // Ledger lines run to the screen's edges, so the list has no side
    // padding; the rows keep the gutter themselves.
    if (widget.asTab) {
      return Scaffold(
        body: TabBody(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              0,
              Layout.tabTop,
              0,
              Layout.tabEnd(context),
            ),
            children: [
              gutter(TabHeader(title, actions: actions)),
              ...children,
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [...actions, const SizedBox(width: 8)],
      ),
      body: ListView(
        padding: EdgeInsets.only(top: 8, bottom: Layout.listEnd(context)),
        children: children,
      ),
    );
  }
}

class _ClientTile extends ConsumerWidget {
  const _ClientTile(this.item, {required this.archived});

  final ClientListItem item;
  final bool archived;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = item.client;
    final n = item.engagements;
    final owes = item.due.isNotEmpty;
    final detail = [
      if (n > 0) '$n ${n == 1 ? 'engagement' : 'engagements'}',
      if (owes)
        item.overdue ? 'Overdue' : 'Not due yet'
      else if (n > 0)
        'Nothing due',
      if (n == 0 && !owes && item.unbilledMinutes == 0) 'No work yet',
      if (item.unbilledMinutes > 0)
        '${hoursOf(item.unbilledMinutes)} h unbilled',
    ].join(' · ');
    final prepare = !archived && item.unbilledMinutes > 0;
    return LedgerRow(
      key: Key('client-row-${c.id}'),
      leading: ClientInitials(c.name),
      title: c.name,
      subtitle: detail,
      value: owes
          ? item.due.entries.map((e) => _money(e.value, e.key)).join(' · ')
          : null,
      valueColor: item.overdue ? Theme.of(context).colorScheme.error : null,
      trailing: archived
          ? TextButton(
              key: Key('client-restore-${c.id}'),
              onPressed: () => archiveClient(ref, c.id, restore: true),
              child: const Text('Restore'),
            )
          : prepare
          ? Padding(
              padding: const EdgeInsetsDirectional.only(start: 10),
              child: LedgerChip(
                key: Key('client-prepare-${c.id}'),
                label: 'Prepare invoice',
                primary: true,
                onPressed: () =>
                    context.push(AppRoutes.consultingToInvoice(c.id)),
              ),
            )
          : null,
      chevron: !archived && !prepare,
      onTap: () => context.push(AppRoutes.consultingClient(c.id)),
    );
  }
}

/// Create client, or Edit for [client] (mockup 03 B). Returns the saved id.
Future<int?> showClientForm(BuildContext context, {ClientRow? client}) =>
    showAppSheet<int>(
      context: context,
      builder: (_) => _ClientForm(client: client),
    );

class _ClientForm extends ConsumerStatefulWidget {
  const _ClientForm({this.client});

  final ClientRow? client;

  @override
  ConsumerState<_ClientForm> createState() => _ClientFormState();
}

class _ClientFormState extends ConsumerState<_ClientForm> {
  late final _name = TextEditingController(text: widget.client?.name);
  late final _pin = TextEditingController(text: widget.client?.kraPin);
  late final _email = TextEditingController(text: widget.client?.email);
  late final _phone = TextEditingController(text: widget.client?.phone);
  late final _currency = TextEditingController(
    text: widget.client?.defaultCurrency,
  );
  late final _due = TextEditingController(
    text: widget.client?.defaultDueDays?.toString(),
  );
  String? _error;
  var _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _pin, _email, _phone, _currency, _due]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = await saveClient(
        ref,
        ClientDetails(
          name: _name.text,
          kraPin: _pin.text,
          email: _email.text,
          phone: _phone.text,
          currency: _currency.text,
          dueDays: int.tryParse(_due.text.trim()),
          address: widget.client?.address,
          notes: widget.client?.notes,
        ),
        id: widget.client?.id,
      );
      if (mounted) Navigator.of(context).pop(id);
    } on StateError catch (e) {
      setState(() => _error = '${e.message}. Open that client to merge.');
    } on ArgumentError catch (e) {
      setState(() => _error = '${e.message}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SheetBody(
      title: widget.client == null ? 'Create client' : 'Client',
      children: [
        SheetTextField('client-form', 'name', 'Name', _name),
        SheetTextField('client-form', 'pin', 'KRA PIN (optional)', _pin),
        SheetTextField(
          'client-form',
          'email',
          'Email',
          _email,
          type: TextInputType.emailAddress,
        ),
        SheetTextField(
          'client-form',
          'phone',
          'Phone',
          _phone,
          type: TextInputType.phone,
        ),
        SheetTextField('client-form', 'currency', 'Currency', _currency),
        SheetTextField(
          'client-form',
          'due',
          'Due days',
          _due,
          type: TextInputType.number,
        ),
        SheetSaveFooter(
          prefix: 'client-form',
          label: 'Save client',
          error: _error,
          onSave: _saving ? null : _save,
        ),
      ],
    );
  }
}
