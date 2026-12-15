import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../domain/time/date_formats.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../application/invoice_providers.dart';
import '../application/reconciliation_providers.dart';
import 'invoices_screen.dart';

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
      appBar: AppBar(title: const Text('Match payments')),
      body: v == null
          ? loaded.hasError
                ? ErrorView(
                    'Payments could not load.',
                    onRetry: () => ref.invalidate(reconciliationProvider),
                  )
                : const LoadingView()
          : ListView(
              padding: Layout.screenList(context),
              children: [
                const SectionTitle('Client says paid'),
                if (v.reported.isEmpty)
                  const EmptyNote('No unverified reports.')
                else
                  Card(
                    child: Column(
                      children: [
                        for (final r in v.reported)
                          _Row(
                            key: Key('recon-reported-${r.id}'),
                            title: Text(r.number ?? 'Invoice'),
                            detail: Text(
                              '${_money(r.outstandingMinor, r.currency)} '
                              'still owed · ${r.clientName} · not verified',
                            ),
                          ),
                      ],
                    ),
                  ),
                const Notice(
                  'A client saying they paid is a note only. It settles '
                  'nothing until you have the money or evidence.',
                ),
                const SectionTitle('Received, waiting to be matched'),
                if (v.awaiting.isEmpty)
                  const EmptyNote('Nothing waiting.')
                else
                  Card(
                    child: Column(
                      children: [
                        for (final p in v.awaiting)
                          _Row(
                            key: Key('recon-awaiting-${p.paymentId}'),
                            title: Text(p.invoiceNumber),
                            detail: Text('${p.client} · ${shortDate(p.on)}'),
                            action: TextButton(
                              key: Key('recon-match-${p.paymentId}'),
                              onPressed: () => _match(context, ref, v, p),
                              child: Text(
                                'Match ${_money(p.receivedMinor, p.currency)}',
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SectionTitle('Money in, not matched'),
                if (v.unmatched.isEmpty)
                  const EmptyNote('All money in is matched.')
                else
                  Card(
                    child: Column(
                      children: [
                        for (final r in v.unmatched)
                          _Row(
                            key: Key('recon-unmatched-${r.transactionId}'),
                            title: Text(_money(r.amountMinor, r.currency)),
                            detail: Text(
                              [r.account, shortDate(r.on), ?r.from].join(' · '),
                            ),
                            action: TextButton(
                              key: Key('recon-credit-${r.transactionId}'),
                              onPressed: () => _keepAsCredit(context, ref, r),
                              child: const Text('Client credit'),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SectionTitle('Matched'),
                if (v.reconciled.isEmpty)
                  const EmptyNote('No matched payments yet.')
                else
                  Card(
                    child: Column(
                      children: [
                        for (final p in v.reconciled)
                          _Row(
                            key: Key('recon-matched-${p.paymentId}'),
                            title: Text(
                              '${p.invoiceNumber} · '
                              '${_money(p.receivedMinor, p.currency)}',
                            ),
                            detail: Text('${p.client} · ${shortDate(p.on)}'),
                            action: TextButton(
                              key: Key('recon-undo-${p.paymentId}'),
                              onPressed: () => _undo(context, ref, p),
                              child: const Text('Undo this match'),
                            ),
                          ),
                      ],
                    ),
                  ),
                const SectionTitle('Client credit'),
                if (v.credits.isEmpty)
                  const EmptyNote('No client has credit.')
                else
                  Card(
                    child: Column(
                      children: [
                        for (final c in v.credits)
                          _Row(
                            key: Key('recon-credits-${c.clientId}'),
                            title: Text(c.client),
                            detail: Text(
                              '${_money(c.minor, c.currency)} · Owed back '
                              'to the client, not income',
                            ),
                            onTap: () => _creditActions(context, ref, c),
                          ),
                      ],
                    ),
                  ),
                const Notice(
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

/// A row whose title and detail take the full width, with its action
/// under them, so long invoice numbers never wrap mid-word.
class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    required this.detail,
    this.action,
    this.onTap,
    super.key,
  });

  final Widget title;
  final Widget detail;
  final Widget? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    title: title,
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [detail, ?action],
    ),
    onTap: onTap,
  );
}
