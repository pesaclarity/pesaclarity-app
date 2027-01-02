import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/app_sheet.dart';
import '../application/timesheet_providers.dart';
import 'clients_list_screen.dart';

/// A client to add to, or a new one; null when dismissed.
Future<ClientView?> pickConsultingClient(BuildContext context, String title) =>
    showAppSheet<ClientView>(
      context: context,
      builder: (context) => Consumer(
        builder: (context, ref, _) {
          final clients = ref.watch(consultingClientsProvider).value;
          return SheetBody(
            title: title,
            subtitle: 'Client',
            children: [
              for (final c in clients ?? const <ClientView>[])
                ListTile(
                  key: Key('pick-client-${c.id}'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(c.name),
                  onTap: () => Navigator.pop(context, c),
                ),
              ListTile(
                key: const Key('pick-client-new'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_add_alt),
                title: const Text('Create client'),
                onTap: () async {
                  final nav = Navigator.of(context);
                  final id = await showClientForm(context);
                  if (id == null) return;
                  final all = await ref.refresh(
                    consultingClientsProvider.future,
                  );
                  nav.pop(all.where((c) => c.id == id).firstOrNull);
                },
              ),
            ],
          );
        },
      ),
    );
