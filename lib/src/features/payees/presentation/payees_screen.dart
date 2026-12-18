import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/categories/default_categories.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page_kit.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../export/application/export_service.dart';
import '../../export/presentation/export_sheet.dart';
import '../application/payee_providers.dart';
import 'payee_sheet.dart';

/// Profile > Payees: numbers waiting for a name, and the payees named so
/// far with the category each applies.
class PayeesScreen extends ConsumerWidget {
  const PayeesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unnamedAsync = ref.watch(unnamedPartiesProvider);
    final namedAsync = ref.watch(payeeSummariesProvider);
    final unnamed = unnamedAsync.value ?? const [];
    final named = namedAsync.value ?? const [];

    final appBar = AppBar(
      title: const Text('Payees'),
      actions: [
        ExportButton(scope: () => const PayeesExport()),
        const AmountsEye(),
        const SizedBox(width: 8),
      ],
    );
    if ((unnamedAsync.hasError && !unnamedAsync.hasValue) ||
        (namedAsync.hasError && !namedAsync.hasValue)) {
      return Scaffold(
        appBar: appBar,
        body: ErrorView(
          'Payees could not load.',
          onRetry: () => ref
            ..invalidate(unnamedPartiesProvider)
            ..invalidate(payeeSummariesProvider),
        ),
      );
    }
    if (!unnamedAsync.hasValue || !namedAsync.hasValue) {
      return Scaffold(appBar: appBar, body: const LoadingView());
    }

    return Scaffold(
      appBar: appBar,
      // Ledger: two groups of lines, no boxes; each line opens its payee.
      body: LedgerListView(
        children: [
          if (unnamed.isNotEmpty) ...[
            LedgerSection('To name', note: '${unnamed.length}'),
            ...ledgerLines(indent: true, [
              for (final party in unnamed)
                LedgerRow(
                  icon: Icons.dialpad_outlined,
                  title: party.printedName ?? party.identifier.label,
                  subtitle: [
                    if (party.printedName != null) party.identifier.label,
                    _paymentsLabel(party.transactionCount),
                    if (party.outMinor > 0)
                      '${shownMoney(context, party.outMinor)} out',
                  ].join(' · '),
                  trailing: const TrailingLink('Name'),
                  chevron: false,
                  onTap: () => showPayeeSheet(
                    context,
                    identifier: party.identifier,
                    suggestedName: party.printedName,
                  ),
                ),
            ]),
          ],
          LedgerSection(
            'Named',
            note: named.isEmpty ? null : '${named.length}',
          ),
          if (named.isEmpty)
            const LedgerNote('Payees you name show here.')
          else
            ...ledgerLines(indent: true, [
              for (final s in named)
                LedgerRow(
                  icon: Icons.person_outline,
                  title: s.payee.displayName,
                  subtitle: [
                    s.categoryName ?? uncategorisedName,
                    _paymentsLabel(s.transactionCount),
                  ].join(' · '),
                  onTap: () => showPayeeSheet(context, payee: s.payee),
                ),
            ]),
          const LedgerNote(
            'Name a number or till once. Its category then applies to every '
            'payment, past and future.',
            top: 16,
          ),
        ],
      ),
    );
  }
}

String _paymentsLabel(int count) =>
    count == 1 ? '1 transaction' : '$count transactions';
