import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/balance_visibility.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../domain/consulting/kra_pin.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/client_providers.dart';
import '../application/home_providers.dart';
import '../application/timesheet_providers.dart';
import 'client_initials.dart';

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

/// Each age's colour on the bar: calm while not due, warmer as it ages.
Color _ageColor(BuildContext context, OwedAge age) {
  final colors = PesaColors.of(context);
  return switch (age) {
    OwedAge.notDue => colors.textMuted,
    OwedAge.upTo30 => colors.warning,
    OwedAge.upTo60 => Theme.of(context).colorScheme.error,
    OwedAge.over60 => colors.danger,
  };
}

/// The currency the lead figure is in: the one most unpaid invoices are
/// in. The others are lines under it; currencies are never added up.
String _leadCurrency(ConsultingHomeView v) {
  final counts = <String, int>{};
  for (final r in v.owedInvoices) {
    counts[r.currency] = (counts[r.currency] ?? 0) + 1;
  }
  final codes = v.owed.keys.toList()
    ..sort((a, b) {
      final byCount = (counts[b] ?? 0).compareTo(counts[a] ?? 0);
      return byCount != 0 ? byCount : a.compareTo(b);
    });
  return codes.first;
}

/// Consulting Home (Ledger): what clients owe as the one figure, with how
/// late it is on a bar under it; then do next, who owes it, this month and
/// expenses to recharge. Currencies are never converted into one total.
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
    final children = v == null
        ? <Widget>[
            if (loaded.hasError)
              ErrorView(
                'Consulting could not load.',
                onRetry: () => ref.invalidate(consultingHomeProvider),
              )
            else
              const LoadingView(),
          ]
        : <Widget>[
            ..._outstanding(v),
            const LedgerSection('Do next'),
            LedgerRow(
              key: const Key('home-unbilled'),
              icon: Icons.schedule_outlined,
              title: 'Unbilled hours',
              subtitle: v.unbilledMinutes == 0
                  ? 'Nothing to bill'
                  : _hours(v.unbilledMinutes),
              onTap: () => context.push(AppRoutes.consultingTimesheet),
            ),
            const LedgerHair(indent: true),
            LedgerRow(
              key: const Key('home-late'),
              icon: v.late.isEmpty
                  ? Icons.check_rounded
                  : Icons.warning_amber_rounded,
              tone: v.late.isEmpty ? null : Theme.of(context).colorScheme.error,
              title: 'Late invoices',
              subtitle: v.late.isEmpty
                  ? 'None late'
                  : '${v.late.length} late · oldest '
                        '${v.late.first.daysLate} days',
              onTap: () => context.push(AppRoutes.consultingInvoices),
            ),
            const LedgerHair(indent: true),
            LedgerRow(
              key: const Key('home-unmatched'),
              icon: Icons.swap_horiz_rounded,
              title: 'Money in to match',
              subtitle: v.unmatched + v.reported == 0
                  ? 'All matched'
                  : '${v.unmatched} not matched · '
                        '${v.reported} reported paid',
              onTap: () => context.push(AppRoutes.consultingReconciliation),
            ),
            LedgerSection(
              'Owed by',
              action: 'Clients',
              actionKey: const Key('home-clients'),
              onAction: () => context.go(AppRoutes.people),
            ),
            ..._owedBy(context, v, clients ?? const []),
            for (final m in merges ?? const <MergeRow>[]) ...[
              const LedgerHair(indent: true),
              LedgerRow(
                key: Key('home-undo-merge-${m.id}'),
                icon: Icons.merge_type_rounded,
                title: 'Clients merged',
                subtitle: 'Undo within $mergeUndoDays days',
                trailing: TextButton(
                  onPressed: () =>
                      ref.read(clientActionsProvider).undoMerge(m.id),
                  child: const Text('Undo'),
                ),
              ),
            ],
            const LedgerHair(indent: true),
            LedgerRow(
              key: const Key('home-legacy'),
              icon: Icons.history_rounded,
              title: 'Older invoices',
              subtitle: 'Made before consulting billing',
              onTap: () => context.push(AppRoutes.consultingLegacy),
            ),
            const LedgerSection('This month'),
            if (v.received.isEmpty)
              const LedgerRow(
                icon: Icons.account_balance_wallet_outlined,
                title: 'Received',
                subtitle: 'Nothing received yet this month.',
              )
            else
              Column(
                key: const Key('home-received'),
                children: [
                  for (final (i, r) in v.received.entries.indexed) ...[
                    if (i > 0) const LedgerHair(indent: true),
                    LedgerRow(
                      icon: Icons.account_balance_wallet_outlined,
                      title: 'Received',
                      subtitle: r.key,
                      value: _money(r.value, r.key),
                    ),
                  ],
                ],
              ),
            LedgerSection(
              'WHT certificates',
              key: const Key('home-wht-summary'),
              note: wht == null || wht.isEmpty
                  ? null
                  : '${wht.where((w) => w.certificate == null).length} '
                        'missing · '
                        '${wht.where((w) => w.certificate != null).length} '
                        'received',
            ),
            if (wht == null || wht.isEmpty)
              const _Note('No tax withheld on your invoices.')
            else
              for (final (i, w) in wht.indexed) ...[
                if (i > 0) const LedgerHair(indent: true),
                LedgerRow(
                  key: Key('home-wht-${w.id}'),
                  icon: Icons.receipt_outlined,
                  tone: w.certificate == null
                      ? PesaColors.of(context).warning
                      : null,
                  title: '${w.number} · ${w.client}',
                  subtitle:
                      '${_money(w.amountMinor, w.currency)} · '
                      '${w.certificate == null ? 'certificate missing' : 'certificate ${w.certificate}'}',
                  trailing: w.certificate != null
                      ? null
                      : TextButton(
                          key: Key('home-wht-add-${w.id}'),
                          onPressed: () => _addCertificate(context, ref, w.id),
                          child: const Text('Add number'),
                        ),
                ),
              ],
            const LedgerSection('Expenses to recharge'),
            if (v.recharge.isEmpty)
              const _Note('No approved expenses waiting.')
            else
              for (final (i, e) in v.recharge.entries.indexed) ...[
                if (i > 0) const LedgerHair(indent: true),
                LedgerRow(
                  key: Key('home-recharge-${e.key}'),
                  icon: Icons.receipt_long_outlined,
                  title: 'Approved, not on an invoice',
                  subtitle: e.key,
                  value: _money(e.value, e.key),
                  onTap: () => context.push(AppRoutes.consultingExpenses),
                ),
              ],
            const _Note(
              'Each currency is shown on its own. Nothing is converted '
              'into one total.',
            ),
          ];
    // A tab (mockup 02 A): under the top bar, titled Home. Ledger lines
    // run to the screen's edges, so the list has no side padding.
    if (asTab) {
      return Scaffold(
        body: TabBody(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              0,
              Layout.tabTop,
              0,
              Layout.tabEnd(context),
            ),
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: ledgerGutter),
                child: TabHeader('Home'),
              ),
              ...children,
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Consulting')),
      body: v == null
          ? children.single
          : ListView(
              padding: EdgeInsets.only(top: 8, bottom: Layout.listEnd(context)),
              children: children,
            ),
    );
  }

  /// The lead figure in one currency, then what is owed in any other.
  List<Widget> _outstanding(ConsultingHomeView v) {
    if (v.owed.isEmpty) {
      return const [
        LedgerHero(
          key: Key('home-outstanding'),
          label: 'Outstanding',
          caption: 'No client owes you anything.',
        ),
      ];
    }
    final lead = _leadCurrency(v);
    return [
      _Outstanding(
        key: Key('home-owed-$lead'),
        currency: lead,
        ages: v.owed[lead]!,
        late: v.late.where((r) => r.currency == lead).length,
      ),
      for (final c in v.owed.entries)
        if (c.key != lead) ...[
          const LedgerHair(),
          LedgerRow(
            key: Key('home-owed-${c.key}'),
            title: 'Also owed in ${c.key}',
            subtitle: [
              for (final a in OwedAge.values)
                if (c.value[a] case final m?) '${_ages[a]} ${_money(m, c.key)}',
            ].join(' · '),
            value: _money(c.value.values.fold(0, (s, m) => s + m), c.key),
          ),
        ],
    ];
  }

  /// Who owes, the latest first, each in its own currency; a client's
  /// line opens them.
  List<Widget> _owedBy(
    BuildContext context,
    ConsultingHomeView v,
    List<ClientView> clients,
  ) {
    final owing = <(String, String), ({int minor, int late})>{};
    for (final r in v.owedInvoices) {
      final k = (r.clientName, r.currency);
      final was = owing[k];
      owing[k] = (
        minor: (was?.minor ?? 0) + r.outstandingMinor,
        late: math.max(was?.late ?? 0, r.daysLate ?? 0),
      );
    }
    if (owing.isEmpty) return const [];
    final ids = {for (final c in clients) c.name: c.id};
    final colors = PesaColors.of(context);
    final error = Theme.of(context).colorScheme.error;
    final rows = owing.entries.toList()
      ..sort((a, b) => b.value.late.compareTo(a.value.late));
    return [
      for (final (i, e) in rows.indexed) ...[
        if (i > 0) const LedgerHair(indent: true),
        LedgerRow(
          key: ids[e.key.$1] == null
              ? null
              : Key('home-client-${ids[e.key.$1]}-${e.key.$2}'),
          leading: ClientInitials(e.key.$1),
          title: e.key.$1,
          subtitle: e.value.late == 0
              ? 'Not due yet'
              : '${e.value.late} days late',
          value: _money(e.value.minor, e.key.$2),
          valueColor: e.value.late > 30
              ? error
              : e.value.late > 0
              ? colors.warning
              : null,
          onTap: ids[e.key.$1] == null
              ? null
              : () => context.push(AppRoutes.consultingClient(ids[e.key.$1]!)),
        ),
      ],
    ];
  }
}

/// Outstanding, the lead figure: what clients owe in [currency], what of
/// it is overdue, and a bar of how late it is. Tapping it opens each age
/// with its amount (Ledger).
class _Outstanding extends StatefulWidget {
  const _Outstanding({
    required this.currency,
    required this.ages,
    required this.late,
    super.key,
  });

  final String currency;
  final Map<OwedAge, int> ages;

  /// Invoices overdue in [currency].
  final int late;

  @override
  State<_Outstanding> createState() => _OutstandingState();
}

class _OutstandingState extends State<_Outstanding> {
  var _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final hidden = AmountsHidden.of(context);
    final code = widget.currency;
    final total = widget.ages.values.fold(0, (s, m) => s + m);
    final overdue = total - (widget.ages[OwedAge.notDue] ?? 0);
    final parts = [
      for (final a in OwedAge.values)
        if (widget.ages[a] case final m? when m > 0) (a, m),
    ];
    final muted = theme.textTheme.bodyMedium!.copyWith(color: colors.textMuted);
    final caption = overdue == 0
        ? Text('None overdue', style: muted)
        : Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: maskAmountsIf(hidden, _money(overdue, code)),
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text:
                      ' overdue · ${widget.late} '
                      '${widget.late == 1 ? 'invoice' : 'invoices'} late',
                ),
              ],
            ),
            style: muted,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            key: const Key('home-outstanding'),
            onTap: () => setState(() => _open = !_open),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LedgerHero(label: 'Outstanding', minor: total, currency: code),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    ledgerGutter,
                    4,
                    ledgerGutter,
                    12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      caption,
                      const SizedBox(height: 14),
                      ExcludeSemantics(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: SizedBox(
                            key: const Key('home-aging-bar'),
                            height: 6,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final (i, (a, m)) in parts.indexed) ...[
                                  if (i > 0) const SizedBox(width: 2),
                                  Expanded(
                                    flex: math.max(1, m * 1000 ~/ total),
                                    child: ColoredBox(
                                      color: _ageColor(context, a),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(
                    ledgerGutter,
                    0,
                    ledgerGutter,
                    8,
                  ),
                  child: Column(
                    children: [
                      for (final (a, m) in parts)
                        ConstrainedBox(
                          key: Key('home-age-${a.name}'),
                          constraints: const BoxConstraints(minHeight: 40),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _ageColor(context, a),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(child: Text(_ages[a]!, style: muted)),
                              const SizedBox(width: 12),
                              FigureText(
                                maskAmountsIf(hidden, _money(m, code)),
                                style: AppTypography.rowAmount(
                                  theme.colorScheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}

/// A muted note in the gutter, such as what an empty section means.
class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(ledgerGutter, 8, ledgerGutter, 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodySmall!
          .copyWith(color: PesaColors.of(context).textMuted),
    ),
  );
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
