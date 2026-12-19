import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../home/presentation/add_menu.dart';
import '../application/timesheet_providers.dart';
import 'clients_list_screen.dart';
import 'time_entry_sheet.dart';
import 'vendors_screen.dart';

/// One action of the consulting Add sheet, in its fixed order (mockup 02 B,
/// decision 3).
enum ConsultingAdd {
  logTime('Log time', Icons.schedule_outlined),
  newClient('New client', Icons.person_add_alt),
  newEngagement('New engagement or contract', Icons.handshake_outlined),
  createInvoice('Create invoice', Icons.request_quote_outlined),
  recordExpense('Record expense', Icons.receipt_outlined),
  addMilestone('Add milestone', Icons.flag_outlined),
  newVendor('New vendor', Icons.storefront_outlined),
  recordPayment('Record payment', Icons.payments_outlined);

  const ConsultingAdd(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// The Add sheet of a consulting space. Never the point-of-sale amount
/// screen. "More ways to record" opens the business Add menu.
Future<void> showConsultingAddMenu(BuildContext context) async {
  final choice = await showAppSheet<Object>(
    context: context,
    builder: (context) => SheetBody(
      title: 'Add',
      children: [
        for (final a in ConsultingAdd.values)
          ListTile(
            key: Key('consulting-add-${a.name}'),
            contentPadding: EdgeInsets.zero,
            leading: Icon(a.icon),
            title: Text(a.label),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.pop(context, a),
          ),
        const Divider(),
        ListTile(
          key: const Key('consulting-add-more'),
          contentPadding: EdgeInsets.zero,
          title: const Text('More ways to record'),
          subtitle: const Text('Add a transaction · Pay yourself · Import'),
          onTap: () => Navigator.pop(context, 'more'),
        ),
      ],
    ),
  );
  if (!context.mounted || choice == null) return;
  if (choice == 'more') return showAddMenu(context, business: true);
  final container = ProviderScope.containerOf(context, listen: false);
  switch (choice as ConsultingAdd) {
    case ConsultingAdd.logTime:
      final today = CalendarDate.local(container.read(clockProvider)());
      await showTimeEntrySheet(context, day: today);
    case ConsultingAdd.newClient:
      await showClientForm(context);
    case ConsultingAdd.newEngagement:
      final client = await _pickClient(context, 'Engagement');
      if (client != null && context.mounted) {
        await context.push(AppRoutes.consultingNewEngagement(client.id));
      }
    case ConsultingAdd.createInvoice:
      await context.push(AppRoutes.consultingNewInvoice);
    case ConsultingAdd.recordExpense:
      await context.push(AppRoutes.consultingExpenses);
    case ConsultingAdd.addMilestone:
      final client = await _pickClient(context, 'Milestone');
      if (client != null && context.mounted) {
        await context.push(AppRoutes.contract(client.name));
      }
    case ConsultingAdd.newVendor:
      await showVendorForm(context);
    case ConsultingAdd.recordPayment:
      // Payments are recorded against an invoice, in the Invoices tab.
      context.go(AppRoutes.money);
  }
}

/// A client to add to, or a new one; null when dismissed.
Future<ClientView?> _pickClient(BuildContext context, String title) =>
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
                title: const Text('New client'),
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
