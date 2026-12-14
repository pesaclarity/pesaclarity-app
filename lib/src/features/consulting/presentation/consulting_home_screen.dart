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
  const ConsultingHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(consultingHomeProvider);
    final v = loaded.value;
    final clients = ref.watch(consultingClientsProvider).value;
    final merges = ref.watch(undoableMergesProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('Consulting')),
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
                const SectionTitle('Owed to you'),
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
                const Notice(
                  'Each currency is shown on its own. Nothing is converted '
                  'into one total.',
                ),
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
