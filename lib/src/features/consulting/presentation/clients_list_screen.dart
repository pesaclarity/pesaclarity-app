import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../data/repositories/consulting_clients_repository.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../application/client_providers.dart';

String _money(int minor, String code) =>
    formatMoney(Money(minor, currency: code), alwaysShowMinorUnits: true);

/// The Clients tab of a consulting space (mockup 03 A): search, clients in
/// use (or archived), and New client. A client needs no sale or invoice.
class ClientsListScreen extends ConsumerStatefulWidget {
  const ClientsListScreen({super.key});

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
    return Scaffold(
      appBar: AppBar(title: Text(_archived ? 'Archived clients' : 'Clients')),
      body: ListView(
        padding: Layout.screenList(context),
        children: [
          TextField(
            key: const Key('clients-search'),
            decoration: const InputDecoration(
              hintText: 'Search clients',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 12),
          if (loaded.hasError && !loaded.hasValue)
            ErrorView(
              'Clients could not load.',
              onRetry: () => ref.invalidate(clientListProvider),
            )
          else if (!loaded.hasValue)
            const LoadingView()
          else if (items.isEmpty)
            EmptyNote(
              q.isNotEmpty
                  ? 'No client matches.'
                  : _archived
                  ? 'No archived clients.'
                  : 'No clients yet.',
            )
          else
            Card(
              child: Column(
                children: [
                  for (final (n, i) in items.indexed) ...[
                    if (n > 0) const Divider(height: 1),
                    _ClientTile(i, archived: _archived),
                  ],
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  key: const Key('clients-show-archived'),
                  style: TextButton.styleFrom(alignment: Alignment.centerLeft),
                  onPressed: () => setState(() => _archived = !_archived),
                  child: Text(
                    _archived
                        ? 'Clients in use'
                        : 'Archived clients ($archivedCount)',
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (!_archived)
            SizedBox(
              height: Layout.minTouch,
              child: FilledButton(
                key: const Key('clients-new'),
                onPressed: () => showClientForm(context),
                child: const Text('New client'),
              ),
            ),
        ],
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
    final due = item.due.entries
        .map((e) => '${_money(e.value, e.key)} due')
        .join(' · ');
    final detail = [
      if (n > 0) '$n ${n == 1 ? 'engagement' : 'engagements'}',
      if (due.isNotEmpty) due else if (n > 0) 'nothing due',
      if (n == 0 && due.isEmpty) 'No work yet',
    ].join(' · ');
    return ListTile(
      key: Key('client-row-${c.id}'),
      title: Text(c.name),
      subtitle: Text(detail),
      trailing: archived
          ? TextButton(
              key: Key('client-restore-${c.id}'),
              onPressed: () => archiveClient(ref, c.id, restore: true),
              child: const Text('Restore'),
            )
          : item.overdue
          ? const Tag('Overdue', tone: Tone.warning)
          : n == 0 && due.isEmpty
          ? const Tag('New')
          : null,
      onTap: () => context.push(AppRoutes.consultingClient(c.id)),
    );
  }
}

/// New client, or Edit for [client] (mockup 03 B). Returns the saved id.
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
    Widget field(
      String key,
      String label,
      TextEditingController c, {
      TextInputType? type,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        key: Key('client-form-$key'),
        controller: c,
        keyboardType: type,
        decoration: InputDecoration(labelText: label),
      ),
    );
    return SheetBody(
      title: widget.client == null ? 'New client' : 'Client',
      children: [
        field('name', 'Name', _name),
        field('pin', 'KRA PIN (optional)', _pin),
        field('email', 'Email', _email, type: TextInputType.emailAddress),
        field('phone', 'Phone', _phone, type: TextInputType.phone),
        field('currency', 'Currency', _currency),
        field('due', 'Due days', _due, type: TextInputType.number),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              _error!,
              key: const Key('client-form-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        SizedBox(
          height: Layout.minTouch,
          child: FilledButton(
            key: const Key('client-form-save'),
            onPressed: _saving ? null : _save,
            child: const Text('Save client'),
          ),
        ),
      ],
    );
  }
}
