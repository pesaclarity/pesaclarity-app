import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/clock.dart';
import '../../../domain/close/day_close.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/people/people.dart';
import '../../../domain/printing/slip.dart';
import '../../../domain/printing/slips.dart';
import '../../../domain/sales/sales_summary.dart';
import '../../../domain/sales/tab.dart';
import '../../../domain/time/business_day.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../../activity/application/activity_providers.dart';
import '../../documents/application/document_providers.dart';
import '../../people/application/people_providers.dart';
import '../../printing/application/printing_providers.dart';
import '../../printing/presentation/print_sheet.dart';
import '../../sales/application/sales_providers.dart';
import '../../sales/presentation/pay_sheet.dart';
import '../../spaces/application/spaces_providers.dart';
import '../../tabs/application/tabs_providers.dart';
import '../../tabs/presentation/tab_screens.dart';
import '../application/business_day_providers.dart';
import '../application/close_day_providers.dart';

/// What happens to a difference between the drawer and the records.
enum _Difference { note, book }

/// Close the day: what the drawer should hold against what was counted,
/// money in still to match, and today's sales. It never books a difference
/// on its own.
class CloseDayScreen extends ConsumerStatefulWidget {
  const CloseDayScreen({super.key});

  @override
  ConsumerState<CloseDayScreen> createState() => _CloseDayScreenState();
}

class _CloseDayScreenState extends ConsumerState<CloseDayScreen> {
  final _counted = TextEditingController();
  final _note = TextEditingController();
  var _difference = _Difference.note;
  var _saving = false;

  @override
  void dispose() {
    _counted.dispose();
    _note.dispose();
    super.dispose();
  }

  String _plain(int minor) => formatMoney(Money(minor), withCurrency: false);

  Future<void> _close(DayCash cash) async {
    final counted = AmountField.amountFrom(_counted.text);
    if (counted == null) return;
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      final now = ref.read(clockProvider)();
      final business = await ref.read(businessDayProvider.future);
      final gap = counted - cash.expectedMinor;
      if (gap != 0 && _difference == _Difference.book) {
        await ref.read(salesControllerProvider).bookCashDifference(gap);
      }
      final note = _note.text.trim();
      await saveDayClose(
        ref,
        DayClose(
          day: business.dayOf(now),
          expectedMinor: cash.expectedMinor,
          countedMinor: counted,
          note: note.isEmpty ? null : note,
        ),
        at: now,
      );
      navigator.pop();
      if (navigator.mounted) {
        showNote(
          navigator.context,
          gap == 0 ? 'Day closed. The drawer matches.' : 'Day closed.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _match(LedgerEntry e) async {
    final controller = ref.read(salesControllerProvider);
    final customers = [
      for (final c
          in ref.read(customersProvider).value ?? const <CustomerAccount>[])
        if (c.owedMinor > 0) c,
    ];
    final choice = await showAppSheet<Object>(
      context: context,
      builder: (context) => SheetBody(
        title: 'What was this payment?',
        subtitle:
            '${e.payeeName ?? e.counterpartyName ?? 'Payment'} · '
            '${formatMoney(Money(e.amountMinor))}',
        children: [
          GroupedSection(
            children: [
              ListTile(
                key: const Key('match-sale'),
                leading: const Icon(Icons.point_of_sale_outlined),
                title: const Text('A sale'),
                onTap: () => Navigator.pop(context, 'sale'),
              ),
              for (final c in customers)
                ListTile(
                  key: Key('match-customer-${c.name}'),
                  leading: const Icon(Icons.person_outline),
                  title: Text('${c.name} paying what they owe'),
                  subtitle: Text('Owes ${_plain(c.owedMinor)}'),
                  onTap: () => Navigator.pop(context, c),
                ),
              ListTile(
                key: const Key('match-other'),
                leading: const Icon(Icons.savings_outlined),
                title: const Text('Other income'),
                onTap: () => Navigator.pop(context, 'other'),
              ),
            ],
          ),
        ],
      ),
    );
    switch (choice) {
      case 'sale':
        await controller.saleFromPayment(e);
      case 'other':
        await controller.otherIncome(e);
      case CustomerAccount(:final name):
        await controller.customerPaidBy(e, name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final business =
        ref.watch(businessDayProvider).value ?? BusinessDay.midnight;
    final today = business.dayOf(ref.watch(clockProvider)());
    final cash = ref.watch(todayCashProvider).value;
    final unmatched = ref.watch(unmatchedTodayProvider).value ?? const [];
    final accounts = ref.watch(activityAccountsProvider).value ?? const {};
    final sales = ref.watch(salesTodayProvider).value?.day;

    Widget pad(Widget child, {double top = 0}) => Padding(
      padding: EdgeInsets.fromLTRB(ledgerGutter, top, ledgerGutter, 0),
      child: child,
    );

    // Ledger (mockup KCloseDay): what the drawer should hold as the one
    // figure, the count under it, then money still to match, today's sales
    // and the close.
    return Scaffold(
      appBar: AppBar(title: const Text('Close the day')),
      body: cash == null
          ? const LoadingView()
          : ListView(
              padding: ledgerList(context, top: 0),
              children: [
                pad(
                  top: 4,
                  Text(
                    business.endsAtHour == 0
                        ? longDate(today)
                        : '${longDate(today)} · business day until '
                              '${business.endLabel}',
                    key: const Key('close-day-date'),
                    style: theme.textTheme.bodyMedium!.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ),
                LedgerHero(
                  key: const Key('close-expected'),
                  label: 'Should be in the drawer',
                  text: _plain(cash.expectedMinor),
                  caption:
                      'Start ${_plain(cash.startMinor)} + in '
                      '${_plain(cash.inMinor)} − out '
                      '${_plain(cash.outMinor)}',
                ),
                pad(
                  top: 18,
                  AmountField(
                    key: const Key('close-counted'),
                    controller: _counted,
                    label: 'Cash you counted',
                    allowZero: true,
                  ),
                ),
                ListenableBuilder(
                  listenable: _counted,
                  builder: (context, _) {
                    final counted = AmountField.amountFrom(_counted.text);
                    if (counted == null || _counted.text.trim().isEmpty) {
                      return const SizedBox.shrink();
                    }
                    final gap = counted - cash.expectedMinor;
                    final strong = theme.textTheme.bodyLarge!.copyWith(
                      fontWeight: FontWeight.w600,
                    );
                    if (gap == 0) {
                      return pad(
                        top: 12,
                        Text(
                          'The drawer matches the records.',
                          style: strong.copyWith(color: colors.successText),
                        ),
                      );
                    }
                    return pad(
                      top: 12,
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '${_plain(gap.abs())} ${gap > 0 ? 'more' : 'less'} '
                            'than the records.',
                            key: const Key('close-gap'),
                            style: strong.copyWith(color: colors.warningOnSoft),
                          ),
                          Text(
                            'Add a missed sale or cost with + if you know '
                            'it, or keep it below.',
                            style: theme.textTheme.bodyMedium!.copyWith(
                              color: colors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 12),
                          AdaptiveSegmented<_Difference>(
                            key: const Key('close-difference'),
                            name: 'The difference',
                            segments: const [
                              (_Difference.note, 'Keep a note'),
                              (_Difference.book, 'Book a cash difference'),
                            ],
                            selected: _difference,
                            segmentKey: (d) => Key(switch (d) {
                              _Difference.note => 'close-note',
                              _Difference.book => 'close-book',
                            }),
                            onChanged: (d) => setState(() => _difference = d),
                          ),
                          const SizedBox(height: 12),
                          LabeledField(
                            label: 'Note (optional)',
                            child: TextField(
                              key: const Key('close-note-text'),
                              controller: _note,
                              textCapitalization: TextCapitalization.sentences,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                if (unmatched.isNotEmpty) ...[
                  LedgerSection(
                    'Payments not matched to a sale',
                    note: '${unmatched.length} waiting',
                  ),
                  for (final (i, e) in unmatched.indexed) ...[
                    if (i > 0) const LedgerHair(indent: true),
                    LedgerRow(
                      key: Key('unmatched-${e.id}'),
                      icon: Icons.schedule,
                      tone: colors.warning,
                      title: e.payeeName ?? e.counterpartyName ?? 'Payment',
                      subtitle:
                          '${accounts[e.accountId]?.name ?? 'Account'} · '
                          '${formatTime(e.occurredAt)}',
                      value: _plain(e.amountMinor),
                      trailing: Padding(
                        padding: const EdgeInsetsDirectional.only(start: 10),
                        child: PillButton(
                          label: 'Match',
                          onPressed: () => _match(e),
                        ),
                      ),
                    ),
                  ],
                  pad(
                    top: 4,
                    Text(
                      'Match a payment to a sale, a customer who owes you, '
                      'or keep it as other income.',
                      style: theme.textTheme.bodySmall!.copyWith(
                        color: colors.mutedSmall(theme.colorScheme.onSurface),
                      ),
                    ),
                  ),
                ],
                if (sales != null) ...[
                  const SizedBox(height: 16),
                  LedgerAmountLine(
                    'Total sales today',
                    _plain(sales.totalMinor),
                    key: const Key('close-sales'),
                    strong: true,
                    detail: sales.byWay.isEmpty
                        ? null
                        : [
                            for (final MapEntry(:key, :value)
                                in sales.byWay.entries)
                              '${methodLabel(key)} ${_plain(value)}',
                          ].join(' · '),
                    valueColor: colors.successText,
                  ),
                ],
                if (ref.watch(openTabsProvider).value case final tabs?
                    when tabs.isNotEmpty) ...[
                  const LedgerHair(),
                  _OpenTabsLine(tabs),
                ],
                pad(
                  top: 16,
                  ListenableBuilder(
                    listenable: _counted,
                    builder: (context, _) => FilledButton(
                      key: const Key('close-day'),
                      onPressed:
                          _saving ||
                              _counted.text.trim().isEmpty ||
                              AmountField.amountFrom(_counted.text) == null
                          ? null
                          : () => _close(cash),
                      child: const Text('Close the day'),
                    ),
                  ),
                ),
                pad(
                  top: 12,
                  OutlinedButton.icon(
                    key: const Key('close-print'),
                    onPressed: () => _print(cash, sales),
                    icon: const Icon(Icons.print_outlined),
                    label: const Text("Print the day's summary"),
                  ),
                ),
              ],
            ),
    );
  }

  Future<void> _print(DayCash cash, SalesDay? sales) async {
    final settings = await ref.read(documentSettingsProvider.future);
    if (!mounted) return;
    final business = await ref.read(businessDayProvider.future);
    if (!mounted) return;
    final now = ref.read(clockProvider)();
    final today = business.dayOf(now);
    final counted = _counted.text.trim().isEmpty
        ? null
        : AmountField.amountFrom(_counted.text);
    Slip slip() => daySummarySlip(
      business: settings.nameOr(ref.read(activeSpaceProvider).name),
      date: longDate(today),
      salesMinor: sales?.totalMinor ?? 0,
      salesByWay: sales?.byWay ?? const {},
      startMinor: cash.startMinor,
      inMinor: cash.inMinor,
      outMinor: cash.outMinor,
      expectedMinor: cash.expectedMinor,
      countedMinor: counted,
      printedAt: formatTime(now),
      label: methodLabel,
      plain: _plain,
    );
    await showPrintSheet(
      context,
      title: "Print the day's summary",
      subtitle: longDate(today),
      name: 'Day summary $today',
      slip: slip,
      pdf: () => slipPdf(slip()),
    );
  }
}

/// Tabs still open at the close, so none is missed: a line that opens
/// them.
class _OpenTabsLine extends StatelessWidget {
  const _OpenTabsLine(this.tabs);

  final List<OpenTab> tabs;

  @override
  Widget build(BuildContext context) {
    final total = formatMoney(
      Money(tabs.fold(0, (sum, t) => sum + t.totalMinor)),
    );
    final names = [for (final t in tabs) t.name];
    final who = names.length == 1
        ? names.single
        : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
    final one = tabs.length == 1;
    return LedgerRow(
      key: const Key('close-see-tabs'),
      icon: Icons.receipt_long_outlined,
      tone: PesaColors.of(context).warning,
      title: one ? 'A tab still open' : 'Tabs still open',
      subtitle: one
          ? '1 tab is still open, $total: $who. Settle it, or keep it '
                'open for the next day.'
          : '${tabs.length} tabs are still open, $total: $who. Settle '
                'them, or keep them open for the next day.',
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const OpenTabsScreen())),
    );
  }
}
