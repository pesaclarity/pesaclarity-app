import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../domain/time/date_formats.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/invoice_providers.dart';
import '../application/reconciliation_providers.dart';
import 'invoices_screen.dart';
import 'more_ledger_parts.dart';

String _money(int minor, String code) =>
    formatMoney(Money(minor, currency: code), alwaysShowMinorUnits: true);

/// Payment reconciliation (mockup 08, doc 18 §7): what the client says,
/// confirmed payments awaiting their transaction, money in not matched,
/// matched payments with undo, and client credits. Matching and undoing
/// add rows; nothing is deleted.
class ReconciliationScreen extends ConsumerWidget {
  const ReconciliationScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(reconciliationProvider);
    final v = loaded.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Reconciliation')),
      body: v == null
          ? loaded.hasError
                ? ErrorView(
                    'Payments could not load.',
                    onRetry: () => ref.invalidate(reconciliationProvider),
                  )
                : const LoadingView()
          : ListView(
              padding: EdgeInsets.only(bottom: Layout.listEnd(context)),
              children: [
                const LedgerSection('Client says paid'),
                if (v.reported.isEmpty)
                  const LedgerNote('No unverified reports.')
                else
                  ...ledgerLines([
                    for (final r in v.reported)
                      MoreLine(
                        key: Key('recon-reported-${r.id}'),
                        title: r.number ?? 'Invoice',
                        subtitle:
                            '${_money(r.outstandingMinor, r.currency)} '
                            'still owed · ${r.clientName} · not verified',
                      ),
                  ]),
                const LedgerNote(
                  'A client saying they paid is a note only. It settles '
                  'nothing until you have the money or evidence.',
                ),
                const LedgerSection('Received, waiting to be matched'),
                if (v.awaiting.isEmpty)
                  const LedgerNote('Nothing waiting.')
                else
                  ...ledgerLines([
                    for (final p in v.awaiting)
                      MoreLine(
                        key: Key('recon-awaiting-${p.paymentId}'),
                        title: p.invoiceNumber,
                        subtitle: '${p.client} · ${shortDate(p.on)}',
                        below: _Action(
                          key: Key('recon-match-${p.paymentId}'),
                          label: 'Match ${_money(p.receivedMinor, p.currency)}',
                          onPressed: () => _match(context, ref, v, p),
                        ),
                      ),
                  ]),
                const LedgerSection('Money in, not matched'),
                if (v.unmatched.isEmpty)
                  const LedgerNote('All money in is matched.')
                else
                  ...ledgerLines([
                    for (final r in v.unmatched)
                      MoreLine(
                        key: Key('recon-unmatched-${r.transactionId}'),
                        title: _money(r.amountMinor, r.currency),
                        subtitle: [
                          r.account,
                          shortDate(r.on),
                          ?r.from,
                        ].join(' · '),
                        below: _Action(
                          key: Key('recon-credit-${r.transactionId}'),
                          label: 'Client credit',
                          onPressed: () => _keepAsCredit(context, ref, r),
                        ),
                      ),
                  ]),
                const LedgerSection('Matched'),
                if (v.reconciled.isEmpty)
                  const LedgerNote('No matched payments yet.')
                else
                  ...ledgerLines([
                    for (final p in v.reconciled)
                      MoreLine(
                        key: Key('recon-matched-${p.paymentId}'),
                        icon: Icons.check,
                        title:
                            '${p.invoiceNumber} · '
                            '${_money(p.receivedMinor, p.currency)}',
                        subtitle: '${p.client} · ${shortDate(p.on)}',
                        below: _Action(
                          key: Key('recon-undo-${p.paymentId}'),
                          label: 'Undo this match',
                          onPressed: () => _undo(context, ref, p),
                        ),
                      ),
                  ], indent: true),
                const LedgerSection('Client credit'),
                if (v.credits.isEmpty)
                  const LedgerNote('No client has credit.')
                else
                  ...ledgerLines([
                    for (final c in v.credits)
                      MoreLine(
                        key: Key('recon-credits-${c.clientId}'),
                        title: c.client,
                        subtitle:
                            '${_money(c.minor, c.currency)} · Owed back '
                            'to the client, not income',
                        onTap: () => _creditActions(context, ref, c),
                      ),
                  ]),
                const SizedBox(height: 8),
                const LedgerNote(
                  'Undo puts a payment back to not matched and reopens the '
                  'invoice. Nothing is deleted.',
                ),
              ],
            ),
    );
  }

  Future<void> _match(
    BuildContext context,
    WidgetRef ref,
    ReconciliationView v,
    MatchView p,
  ) => showAppSheet<void>(
    context: context,
    builder: (context) => SheetBody(
      title: 'Match ${p.invoiceNumber}',
      subtitle: 'Pick the money in it came with',
      children: [
        for (final r in v.unmatched)
          if (r.currency == p.currency)
            ListTile(
              key: Key('recon-pick-${r.transactionId}'),
              title: Text(_money(r.amountMinor, r.currency)),
              subtitle: Text('${r.account} · ${shortDate(r.on)}'),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                Navigator.of(context).pop();
                try {
                  await ref.read(reconcilingProvider).match(p, r.transactionId);
                } on Object catch (e) {
                  messenger.showSnackBar(SnackBar(content: Text('$e')));
                }
              },
            ),
        if (!v.unmatched.any((r) => r.currency == p.currency))
          const EmptyNote('No money in to match in this currency.'),
      ],
    ),
  );

  Future<void> _undo(BuildContext context, WidgetRef ref, MatchView p) =>
      showAppSheet<void>(
        context: context,
        builder: (context) => DatedReasonSheet(
          keyPrefix: 'recon-undo',
          title: 'Undo this match',
          subtitle: '${p.invoiceNumber} · ${p.client}',
          earliest: p.on,
          button: 'Undo match',
          onSave: (on, reason) =>
              ref.read(reconcilingProvider).undo(p, on: on, reason: reason),
        ),
      );

  Future<void> _keepAsCredit(
    BuildContext context,
    WidgetRef ref,
    ReceiptView r,
  ) async {
    final clients = await ref.read(reconcilingProvider).clients();
    if (!context.mounted) return;
    await showAppSheet<void>(
      context: context,
      builder: (context) => SheetBody(
        title: 'Keep as client credit',
        subtitle:
            'Money in matched to no invoice is owed back to the client, '
            'never income.',
        children: [
          for (final (id, name) in clients)
            ListTile(
              key: Key('recon-credit-client-$id'),
              title: Text(name),
              onTap: () async {
                Navigator.of(context).pop();
                await ref.read(reconcilingProvider).keepAsCredit(r, id);
              },
            ),
        ],
      ),
    );
  }

  Future<void> _creditActions(
    BuildContext context,
    WidgetRef ref,
    CreditView c,
  ) => showAppSheet<void>(
    context: context,
    builder: (context) => SheetBody(
      title: '${c.client} credit',
      subtitle: _money(c.minor, c.currency),
      children: [
        ListTile(
          key: const Key('recon-refund'),
          leading: const Icon(Icons.undo),
          title: Text('Refund ${_money(c.minor, c.currency)}'),
          onTap: () async {
            Navigator.of(context).pop();
            await ref.read(reconcilingProvider).refund(c, c.minor);
          },
        ),
        ListTile(
          key: const Key('recon-release'),
          leading: const Icon(Icons.gavel),
          title: const Text('Release to income'),
          subtitle: const Text(
            'Exceptional: needs your documented reason and approval',
          ),
          onTap: () {
            Navigator.of(context).pop();
            showAppSheet<void>(
              context: context,
              builder: (context) => DatedReasonSheet(
                keyPrefix: 'recon-release',
                title: 'Release credit to income',
                subtitle: '${c.client} · ${_money(c.minor, c.currency)}',
                dateLabel: 'Released on',
                note:
                    'Saving records your approval with this reason. A '
                    'credit is never released automatically.',
                button: 'Approve release',
                onSave: (on, reason) => ref
                    .read(reconcilingProvider)
                    .release(c, c.minor, on: on, reason: reason),
              ),
            );
          },
        ),
      ],
    ),
  );
}

/// A line's one action, in the link colour, under its name so long
/// invoice numbers never wrap mid-word.
class _Action extends StatelessWidget {
  const _Action({required this.label, required this.onPressed, super.key});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: PesaColors.of(context).link,
      minimumSize: const Size(48, 48),
      padding: EdgeInsets.zero,
      alignment: AlignmentDirectional.centerStart,
    ),
    child: Text(label),
  );
}
