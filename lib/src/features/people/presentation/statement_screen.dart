import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/people/people.dart';
import '../../../domain/spaces/business_setup.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../currency/application/currency_controller.dart';
import '../../printing/presentation/print_sheet.dart';
import '../../sales/presentation/records_sheets.dart';
import '../../spaces/application/business_setup_providers.dart';
import '../application/people_providers.dart';
import '../application/statement_pdf.dart';
import 'people_screen.dart';

/// A customer's statement: what they owe, how to collect it, and every
/// credit sale and payment.
class CustomerStatementScreen extends ConsumerWidget {
  const CustomerStatementScreen({required this.name, super.key});

  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final loaded = ref.watch(customersProvider);
    final customers = loaded.value;
    final c = customers
        ?.where((c) => c.name.toLowerCase() == name.trim().toLowerCase())
        .firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: Text(name),
        actions: [
          if (ref.watch(businessSetupProvider).value?.sells ==
              BusinessSells.services)
            IconButton(
              key: const Key('statement-contract'),
              tooltip: 'Contract',
              icon: const Icon(Icons.handshake_outlined),
              onPressed: () => context.push(AppRoutes.contract(name)),
            ),
          if (c != null)
            IconButton(
              key: const Key('statement-print'),
              tooltip: 'Print the statement',
              icon: const Icon(Icons.print_outlined),
              onPressed: () {
                final sender = ref.read(statementSenderProvider);
                showPrintSheet(
                  context,
                  title: 'Print statement',
                  subtitle: c.name,
                  name: sender.fileName(c),
                  pdf: () => sender.pdf(c),
                  fullPage: true,
                );
              },
            ),
          if (c != null)
            IconButton(
              key: const Key('statement-share'),
              tooltip: 'Share the statement (PDF)',
              icon: const Icon(Icons.ios_share),
              onPressed: () async {
                try {
                  await ref.read(statementSenderProvider).share(c);
                } on Object {
                  if (context.mounted) {
                    showNote(
                      context,
                      'The statement was not made. Try again.',
                      problem: true,
                    );
                  }
                }
              },
            ),
          const AmountsEye(),
          const SizedBox(width: 8),
        ],
      ),
      body: loaded.hasError && !loaded.hasValue
          ? ErrorView(
              'This statement could not load.',
              onRetry: () => ref.invalidate(customersProvider),
            )
          : customers == null
          ? const LoadingView()
          : c == null
          ? ListView(
              padding: Layout.screenList(context),
              children: const [
                EmptyNote('Credit sales and payments show here.'),
              ],
            )
          : _Statement(
              headline: 'Owes you',
              owedMinor: c.owedMinor,
              standing: customerStanding(c, today: today),
              history: c.history,
              actions: [
                if (c.owedMinor > 0) ...[
                  LedgerChip(
                    key: const Key('statement-got-paid'),
                    label: 'Got paid',
                    primary: true,
                    onPressed: () =>
                        showGotPaidSheet(context, customer: c.name),
                  ),
                  LedgerChip(
                    key: const Key('statement-remind'),
                    label: 'Remind',
                    icon: Icons.send_outlined,
                    onPressed: () => remindCustomer(context, ref, c),
                  ),
                ],
              ],
            ),
    );
  }
}

/// A supplier's statement: what the business owes them, and every purchase
/// and payment.
class SupplierStatementScreen extends ConsumerWidget {
  const SupplierStatementScreen({required this.debtId, super.key});

  final int debtId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final loadedSuppliers = ref.watch(suppliersProvider);
    final loadedHistory = ref.watch(supplierHistoryProvider(debtId));
    final suppliers = loadedSuppliers.value;
    final s = suppliers?.where((s) => s.debt.id == debtId).firstOrNull;
    final history = loadedHistory.value;
    final due = s?.nextDue;
    final failed =
        (loadedSuppliers.hasError && !loadedSuppliers.hasValue) ||
        (loadedHistory.hasError && !loadedHistory.hasValue);
    return Scaffold(
      appBar: AppBar(
        title: Text(s?.name ?? 'Supplier'),
        actions: const [AmountsEye(), SizedBox(width: 8)],
      ),
      body: failed
          ? ErrorView(
              'This statement could not load.',
              onRetry: () {
                ref
                  ..invalidate(suppliersProvider)
                  ..invalidate(supplierHistoryProvider(debtId));
              },
            )
          : suppliers == null || history == null
          ? const LoadingView()
          : _Statement(
              headline: 'You owe',
              owedMinor: s?.owedMinor ?? 0,
              standing: due == null
                  ? ''
                  : due == today
                  ? 'Due today'
                  : 'Due ${dayLabel(due, thisYear: today.year)}',
              history: history,
              actions: [
                if (s != null)
                  LedgerChip(
                    key: const Key('statement-paid'),
                    label: 'Paid',
                    primary: true,
                    onPressed: () => showPaidSheet(context, debtId: debtId),
                  ),
              ],
            ),
    );
  }
}

/// Ledger (mockup KCustomer and KSupplier): what is owed as the one
/// figure, the actions as chips under it, then every credit sale, purchase
/// and payment as a line.
class _Statement extends ConsumerWidget {
  const _Statement({
    required this.headline,
    required this.owedMinor,
    required this.standing,
    required this.history,
    required this.actions,
  });

  final String headline;
  final int owedMinor;
  final String standing;
  final List<StatementLine> history;

  /// The chips under the figure: Got paid and Remind, or Paid.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PesaColors.of(context);
    final hidden = AmountsHidden.of(context);
    String plain(int minor) =>
        moneyOrHidden(minor, hidden: hidden, withCurrency: false);

    return ListView(
      padding: ledgerList(context, top: 0),
      children: [
        LedgerHero(
          key: const Key('statement-owed'),
          label: headline,
          minor: owedMinor,
          currency: ref.watch(baseCurrencyProvider),
          caption: standing.isEmpty ? null : standing,
        ),
        if (actions.isNotEmpty) LedgerChips(children: actions),
        LedgerSection(
          'History',
          note: history.isEmpty ? null : '${history.length}',
        ),
        if (history.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: ledgerGutter),
            child: EmptyNote('Credit sales and payments show here.'),
          ),
        for (final (i, line) in history.indexed) ...[
          if (i > 0) const LedgerHair(indent: true),
          LedgerRow(
            icon: line.amountMinor < 0 ? Icons.south_west : Icons.north_east,
            tone: line.amountMinor < 0 ? colors.successText : null,
            title: line.label,
            subtitle: shortDate(line.date),
            value: line.amountMinor > 0
                ? '+${plain(line.amountMinor)}'
                : '-${plain(-line.amountMinor)}',
            valueColor: line.amountMinor < 0 ? colors.successText : null,
          ),
        ],
      ],
    );
  }
}
