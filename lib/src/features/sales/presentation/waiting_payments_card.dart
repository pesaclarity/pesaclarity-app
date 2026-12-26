import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/sales/sale_matching.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../theme/pesa_colors.dart';
import '../application/sales_providers.dart';
import 'choose_payments_sheet.dart';
import 'pay_sheet.dart';

/// Sales on Today whose M-Pesa or bank payment has not come in yet. Each
/// matches on its own when the message carries its code or names its
/// customer (DB-19); tapping one offers messages of its amount and time to
/// confirm, and what else to do with it.
class WaitingPaymentsCard extends ConsumerWidget {
  const WaitingPaymentsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = ref.watch(waitingPaymentsProvider).value ?? const [];
    if (waiting.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final controller = ref.read(salesControllerProvider);

    // Ledger: a section title with the count, then one line a payment.
    return Column(
      key: const Key('waiting-payments'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LedgerSection('Waiting for payment', note: '${waiting.length}'),
        Padding(
          padding: const EdgeInsets.fromLTRB(ledgerGutter, 0, ledgerGutter, 4),
          child: Text(
            'Each one matches on its own when the message names the '
            'customer or its code. Otherwise tap it to confirm.',
            style: theme.textTheme.bodySmall!.copyWith(color: colors.textMuted),
          ),
        ),
        for (final (i, w) in waiting.indexed) ...[
          if (i > 0) const LedgerHair(indent: true),
          LedgerRow(
            key: Key('waiting-${w.kind.name}-${w.id}'),
            onTap: () => _choose(context, controller, w),
            icon: Icons.schedule,
            tone: colors.warning,
            title: waitingTitle(w),
            subtitle: _detail(w),
            value: shownMoney(context, w.amountMinor, currency: w.currency),
          ),
        ],
      ],
    );
  }

  /// A small sheet with what can be done with [payment]: confirm a
  /// message of its amount and time with one tap (DB-19: amount and time
  /// alone never match on their own), choose its payments (a sale can be
  /// paid by payments of other amounts), say it was paid in cash, or
  /// delete it.
  Future<void> _choose(
    BuildContext context,
    SalesController controller,
    WaitingPayment payment,
  ) async {
    final amount = shownMoney(
      context,
      payment.amountMinor,
      currency: payment.currency,
    );
    final choice = await showAppSheet<Object>(
      context: context,
      builder: (context) {
        final error = Theme.of(context).colorScheme.error;
        return SheetBody(
          title: waitingTitle(payment),
          subtitle: '$amount · ${_detail(payment)}',
          children: [
            Consumer(
              builder: (context, ref, _) {
                final suggested =
                    ref.watch(_suggestionsProvider(payment)).value ?? const [];
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final e in suggested.take(_suggestions))
                      ListTile(
                        key: Key('waiting-suggest-${e.id}'),
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.check_circle_outline),
                        title: Text(
                          payment.kind.isInflow
                              ? 'Paid by ${_who(e) ?? 'this message'}'
                              : 'Sent to ${_who(e) ?? 'this message'}',
                        ),
                        subtitle: Text(
                          [?e.receiptNo, formatTime(e.occurredAt)].join(' · '),
                        ),
                        onTap: () => Navigator.pop(context, e),
                      ),
                  ],
                );
              },
            ),
            if (payment.kind == WaitingKind.sale)
              ListTile(
                key: const Key('waiting-choose'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.checklist_outlined),
                title: const Text('Choose payments'),
                subtitle: const Text('When it came in parts or another amount'),
                onTap: () => Navigator.pop(context, _Choice.choose),
              ),
            ListTile(
              key: const Key('waiting-cash'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.payments_outlined),
              title: const Text('It was paid in cash'),
              onTap: () => Navigator.pop(context, _Choice.cash),
            ),
            ListTile(
              key: const Key('waiting-delete'),
              contentPadding: EdgeInsets.zero,
              iconColor: error,
              textColor: error,
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete it'),
              onTap: () => Navigator.pop(context, _Choice.remove),
            ),
          ],
        );
      },
    );
    if (!context.mounted) return;
    switch (choice) {
      case final LedgerEntry e:
        await controller.confirm(payment, e);
      case _Choice.choose:
        await showChoosePaymentsSheet(context, payment);
      case _Choice.cash:
        await controller.paidInCash(payment);
      case _Choice.remove:
        await _confirmRemove(context, controller, payment);
      case _:
        break;
    }
  }

  Future<void> _confirmRemove(
    BuildContext context,
    SalesController controller,
    WaitingPayment payment,
  ) async {
    final sale = payment.kind == WaitingKind.sale;
    final remove = await confirmDelete(
      context,
      title: sale ? 'Delete this sale?' : 'Delete this record?',
      body: sale ? "It comes off today's sales." : 'It comes off your records.',
    );
    if (remove) await controller.removeWaiting(payment);
  }
}

enum _Choice { choose, cash, remove }

/// Messages of a waiting payment's amount and time, to confirm with one
/// tap (DB-19).
final _suggestionsProvider = FutureProvider.autoDispose
    .family<List<LedgerEntry>, WaitingPayment>(
      (ref, w) => ref.read(salesControllerProvider).suggestionsFor(w),
    );

/// How many messages of the right amount and time to offer.
const _suggestions = 3;

/// Who the message names, if anyone.
String? _who(LedgerEntry e) {
  for (final name in [e.counterpartyName, e.payeeName, e.counterpartyValue]) {
    if (name != null && name.trim().isNotEmpty) return name.trim();
  }
  return null;
}

/// What it was for and when: `Avocados · 14:30`.
String _detail(WaitingPayment w) => [
  switch (w.kind) {
    WaitingKind.sale => w.note ?? 'Other sale',
    WaitingKind.bought => w.note ?? 'Bought',
    WaitingKind.gotPaid => 'What they owe',
    WaitingKind.paid => 'What you owe',
    WaitingKind.paidYourself => 'Pay yourself',
    WaitingKind.payFromBusiness => 'From your business',
    WaitingKind.change => 'Change',
    WaitingKind.putIn => 'Put money in',
    WaitingKind.putIntoBusiness => 'Into your business',
  },
  formatTime(w.at),
].join(' · ');

/// What a waiting payment is, in a line: `Sale by M-Pesa`, `Otieno paid by
/// M-Pesa`. Its amount shows at the end of its row.
String waitingTitle(WaitingPayment w) {
  final how = methodName(w.method);
  final who = w.party;
  return switch (w.kind) {
    WaitingKind.sale => 'Sale by $how',
    WaitingKind.bought => who == null ? 'Bought by $how' : 'To $who by $how',
    WaitingKind.gotPaid => '${who ?? 'A customer'} paid by $how',
    WaitingKind.paid => 'Paid ${who ?? 'a supplier'} by $how',
    WaitingKind.paidYourself => 'Paid yourself by $how',
    WaitingKind.payFromBusiness => 'From your business by $how',
    WaitingKind.change =>
      who == null ? 'Change by $how' : 'Change to $who by $how',
    WaitingKind.putIn => 'Put money in by $how',
    WaitingKind.putIntoBusiness => 'Into your business by $how',
  };
}
