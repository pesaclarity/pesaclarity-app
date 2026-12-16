import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../domain/consulting/kra_pin.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../application/client_providers.dart';
import '../application/home_providers.dart';
import '../application/timesheet_providers.dart';

String _money(int minor, String code) =>
    formatMoney(Money(minor, currency: code), alwaysShowMinorUnits: true);

String _hours(int minutes) =>
    '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')} min';

const _ages = {
  OwedAge.notDue: 'Not due yet',
  OwedAge.upTo30: '1 to 30 days late',
  OwedAge.upTo60: '31 to 60 days late',
  OwedAge.over60: 'Over 60 days late',
};

/// Consulting Home (mockup 04): do next, then what clients owe by age in
/// each currency. Currencies are never converted into one total.
class ConsultingHomeScreen extends ConsumerWidget {
  const ConsultingHomeScreen({this.asTab = false, super.key});

  /// Shown as a consulting space's Home tab (mockup 02 A), titled Home.
  final bool asTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(consultingHomeProvider);
    final v = loaded.value;
    final clients = ref.watch(consultingClientsProvider).value;
    final merges = ref.watch(undoableMergesProvider).value;
    final wht = ref.watch(whtCertificatesProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(asTab ? 'Home' : 'Consulting')),
      body: v == null
          ? loaded.hasError
                ? ErrorView(
                    'Consulting could not load.',
                    onRetry: () => ref.invalidate(consultingHomeProvider),
                  )
                : const LoadingView()
          : ListView(
              padding: Layout.screenList(context),
              children: [
                const SectionTitle('Do next'),
                Card(
                  child: Column(
                    children: [
                      _Todo(
                        key: const Key('home-unbilled'),
                        title: 'Unbilled hours',
                        detail: v.unbilledMinutes == 0
                            ? 'Nothing to bill'
                            : _hours(v.unbilledMinutes),
                        route: AppRoutes.consultingTimesheet,
                      ),
                      _Todo(
                        key: const Key('home-late'),
                        title: 'Late invoices',
                        detail: v.late.isEmpty
                            ? 'None late'
                            : '${v.late.length} late · oldest '
                                  '${v.late.first.daysLate} days',
                        route: AppRoutes.consultingInvoices,
                      ),
                      _Todo(
                        key: const Key('home-unmatched'),
                        title: 'Money in to match',
                        detail: v.unmatched + v.reported == 0
                            ? 'All matched'
                            : '${v.unmatched} not matched · '
                                  '${v.reported} reported paid',
                        route: AppRoutes.consultingReconciliation,
                      ),
                    ],
                  ),
                ),
                const SectionTitle('Outstanding'),
                if (v.owed.isEmpty)
                  const EmptyNote('No client owes you anything.')
                else
                  for (final c in v.owed.entries)
                    Card(
                      key: Key('home-owed-${c.key}'),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _money(
                                c.value.values.fold(0, (s, m) => s + m),
                                c.key,
                              ),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            for (final a in OwedAge.values)
                              if (c.value[a] case final m?)
                                Text('${_ages[a]}: ${_money(m, c.key)}'),
                          ],
                        ),
                      ),
                    ),
                const SectionTitle('Received this month'),
                if (v.received.isEmpty)
                  const EmptyNote('Nothing received yet this month.')
                else
                  Card(
                    key: const Key('home-received'),
                    child: Column(
                      children: [
                        for (final r in v.received.entries)
                          ListTile(
                            title: Text(r.key),
                            trailing: Text(_money(r.value, r.key)),
                          ),
                      ],
                    ),
                  ),
                const Notice(
                  'Each currency is shown on its own. Nothing is converted '
                  'into one total.',
                ),
                const SectionTitle('WHT certificates'),
                if (wht == null || wht.isEmpty)
                  const EmptyNote('No tax withheld on your invoices.')
                else ...[
                  Text(
                    '${wht.where((w) => w.certificate == null).length} '
                    'missing · '
                    '${wht.where((w) => w.certificate != null).length} '
                    'received',
                    key: const Key('home-wht-summary'),
                  ),
                  for (final w in wht)
                    ListTile(
                      key: Key('home-wht-${w.id}'),
                      title: Text('${w.number} · ${w.client}'),
                      subtitle: Text(
                        '${_money(w.amountMinor, w.currency)} · '
                        '${w.certificate == null ? 'certificate missing' : 'certificate ${w.certificate}'}',
                      ),
                      trailing: w.certificate != null
                          ? null
                          : TextButton(
                              key: Key('home-wht-add-${w.id}'),
                              onPressed: () =>
                                  _addCertificate(context, ref, w.id),
                              child: const Text('Add number'),
                            ),
                    ),
                ],
                const SectionTitle('Clients'),
                for (final c in clients ?? const <ClientView>[])
                  ListTile(
                    key: Key('home-client-${c.id}'),
                    title: Text(c.name),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(AppRoutes.consultingClient(c.id)),
                  ),
                for (final m in merges ?? const <MergeRow>[])
                  ListTile(
                    key: Key('home-undo-merge-${m.id}'),
                    title: const Text('Clients merged'),
                    subtitle: const Text('Undo within $mergeUndoDays days'),
                    trailing: TextButton(
                      onPressed: () =>
                          ref.read(clientActionsProvider).undoMerge(m.id),
                      child: const Text('Undo'),
                    ),
                  ),
                ListTile(
                  key: const Key('home-legacy'),
                  title: const Text('Older invoices'),
                  subtitle: const Text('Made before consulting billing'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push(AppRoutes.consultingLegacy),
                ),
                const SectionTitle('Expenses to recharge'),
                if (v.recharge.isEmpty)
                  const EmptyNote('No approved expenses waiting.')
                else
                  for (final e in v.recharge.entries)
                    Text(
                      _money(e.value, e.key),
                      key: Key('home-recharge-${e.key}'),
                    ),
              ],
            ),
    );
  }
}

Future<void> _addCertificate(
  BuildContext context,
  WidgetRef ref,
  int id,
) async {
  final text = TextEditingController();
  final number = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Certificate number'),
      content: TextField(
        key: const Key('home-wht-field'),
        controller: text,
        decoration: const InputDecoration(
          labelText: "As on the client's certificate",
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('home-wht-save'),
          onPressed: () => Navigator.of(context).pop(text.text),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (number == null) return;
  await setWhtCertificate(ref, id, number);
}

class _Todo extends StatelessWidget {
  const _Todo({
    super.key,
    required this.title,
    required this.detail,
    required this.route,
  });

  final String title;
  final String detail;
  final String route;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    subtitle: Text(detail),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => context.push(route),
  );
}
