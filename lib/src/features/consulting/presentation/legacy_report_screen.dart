import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../domain/consulting/billing/legacy_report.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../application/legacy_providers.dart';

const _status = {
  LegacyStatus.linkedResolved: 'Linked, counted once',
  LegacyStatus.possibleDuplicate: 'Possible duplicate',
  LegacyStatus.legacyOnly: 'Older invoice only',
};

const _resolutions = {
  'kept_both': 'Both are real',
  'void_this': 'Void the older one',
  'merged': 'Same invoice',
};

/// Invoices made before consulting billing (doc 18 §11): each with its
/// status and Books effect. A possible duplicate is never merged on its
/// own; the person says what it is, and that is recorded. Nothing is
/// deleted.
class LegacyReportScreen extends ConsumerWidget {
  const LegacyReportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(legacyReportProvider);
    final rows = loaded.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Older invoices')),
      body: rows == null
          ? loaded.hasError
                ? ErrorView(
                    'The report could not load.',
                    onRetry: () => ref.invalidate(legacyReportProvider),
                  )
                : const LoadingView()
          : ListView(
              padding: Layout.screenList(context),
              children: [
                const Notice(
                  'Invoices made before consulting billing. A possible '
                  'duplicate counts in the Books twice until you say what '
                  'it is.',
                ),
                if (rows.isEmpty) const EmptyNote('No older invoices.'),
                for (final r in rows) _Row(r),
              ],
            ),
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row(this.r);

  final LegacyReportRow r;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = r.legacy;
    final c = r.consulting;
    String m(LegacyInvoiceFacts f) => formatMoney(
      Money(f.totalMinor, currency: f.currency),
      alwaysShowMinorUnits: true,
    );
    return Card(
      key: Key('legacy-${l.id}'),
      child: Padding(
        padding: const EdgeInsets.all(Layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${l.number} · ${l.client}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('${m(l)} · ${_status[r.status]}'),
            if (c != null) Text('Consulting ${c.number} · ${m(c)}'),
            if (r.why.isNotEmpty) Text(r.why),
            Text(switch (r.status) {
              LegacyStatus.linkedResolved =>
                l.resolution == 'kept_both'
                    ? 'Books: both count'
                    : 'Books: counted once, through the consulting invoice',
              LegacyStatus.possibleDuplicate =>
                'Books: both count until you decide',
              LegacyStatus.legacyOnly => 'Books: counts as it was',
            }),
            if (r.status == LegacyStatus.possibleDuplicate && c != null) ...[
              const SectionTitle('What is it?'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final MapEntry(key: k, value: label)
                      in _resolutions.entries)
                    OutlinedButton(
                      key: Key('legacy-${l.id}-$k'),
                      onPressed: () => ref
                          .read(legacyActionsProvider)
                          .resolve(l.id, consultingId: c.id, resolution: k),
                      child: Text(label),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
