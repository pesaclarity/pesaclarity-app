import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/plan/bill_placements.dart';
import '../../../domain/plan/month_plan.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/marks.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/pesa_colors.dart';
import '../../debts/presentation/debts_screen.dart' show monthLabel;
import '../application/bill_allocation.dart';
import '../application/plan_providers.dart';
import 'plan_screen.dart' show dayLabel;

/// What "Which bills?" says (Phase 1, screen 6; audits SB-6b, SB-6c, SB-9).
abstract final class WhichBillsText {
  static const title = 'Which bills?';
  static const action = 'Which bills?';
  static String bill(String month, String? due, String owed) =>
      [month, ?due, '$owed owed'].join(' · ');
  static String due(String day) => 'due $day';
  static const leftToPlace = 'Left to place';
  static const rule =
      'A bill is paid only by what is placed on it, never by category, '
      'amount or date alone. One payment can cover several bills; a bill '
      'can take several payments.';
  static const save = 'Save';
  static const none = 'No bills in this category to place it on.';
  static String toPlace(String amount) => '$amount to place';
  static const toPlaceTitle = 'Which payment?';
  static const toPlaceWhy =
      'This category has more than one bill owing. Choose a payment, then '
      'the bills it paid.';
}

/// Opens "Which bills?" for transaction [id], which happened [at].
Future<void> showWhichBillsSheet(
  BuildContext context, {
  required int id,
  required DateTime at,
}) => showAppSheet<void>(
  context: context,
  builder: (_) => WhichBillsSheet(id: id, at: at),
);

/// "Which bills?" on a payment's detail: shown for money out with a
/// category that has a bill in Plan. Nothing otherwise.
class WhichBillsButton extends ConsumerWidget {
  const WhichBillsButton({required this.id, required this.at, super.key});

  final int id;
  final DateTime at;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choices = ref.watch(billChoicesProvider((id, at))).value;
    if (choices == null || choices.bills.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: OutlinedButton.icon(
        key: const Key('which-bills'),
        icon: const Icon(Icons.receipt_long_outlined),
        label: const Text(WhichBillsText.action),
        onPressed: () => showWhichBillsSheet(context, id: id, at: at),
      ),
    );
  }
}

class WhichBillsSheet extends ConsumerWidget {
  const WhichBillsSheet({required this.id, required this.at, super.key});

  final int id;
  final DateTime at;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choices = ref.watch(billChoicesProvider((id, at))).value;
    if (choices == null) {
      return const SheetBody(
        title: WhichBillsText.title,
        children: [Center(child: CircularProgressIndicator())],
      );
    }
    return _Form(key: ValueKey(id), choices: choices);
  }
}

class _Form extends ConsumerStatefulWidget {
  const _Form({required this.choices, super.key});

  final BillChoices choices;

  @override
  ConsumerState<_Form> createState() => _FormState();
}

class _FormState extends ConsumerState<_Form> {
  late final Map<BillRef, TextEditingController> _amounts = {
    for (final b in widget.choices.bills)
      b.bill: TextEditingController(
        text: switch (widget.choices.prefill[b.bill]) {
          final minor? when minor > 0 => formatMoney(
            Money(minor),
            withCurrency: false,
          ),
          _ => '',
        },
      ),
  };
  var _saving = false;

  @override
  void dispose() {
    for (final c in _amounts.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<BillRef, int> get _placed => {
    for (final MapEntry(:key, :value) in _amounts.entries)
      key: parseMoneyMinor(value.text) ?? 0,
  };

  bool get _readable => _amounts.values.every(
    (c) => c.text.trim().isEmpty || parseMoneyMinor(c.text) != null,
  );

  Future<void> _save() async {
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    await placeOnBills(ref, widget.choices.entry.id, _placed);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.choices.entry;
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final left =
        entry.amountMinor - _placed.values.fold<int>(0, (a, b) => a + b);
    final canSave = !_saving && left >= 0 && _readable;
    return SheetBody(
      title: WhichBillsText.title,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            title: Text(_payee(entry)),
            subtitle: Text(dayLabel(entry.date)),
            trailing: Text(
              '−${shownMoney(context, entry.amountMinor)}',
              style: AppTypography.rowAmount(theme.colorScheme.onSurface),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (widget.choices.bills.isEmpty)
          const Text(WhichBillsText.none)
        else
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (i, b) in widget.choices.bills.indexed) ...[
                  if (i > 0) const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(b.name, style: theme.textTheme.bodyLarge),
                              Text(
                                WhichBillsText.bill(
                                  monthLabel(b.month).split(' ').first,
                                  b.due == null
                                      ? null
                                      : WhichBillsText.due(_ordinal(b.due!)),
                                  shownMoney(context, b.owedMinor),
                                ),
                                style: theme.textTheme.bodySmall!.copyWith(
                                  color: colors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 128,
                          child: AmountField(
                            key: Key('which-bills-${_key(b.bill)}'),
                            controller: _amounts[b.bill]!,
                            label: b.name,
                            allowZero: true,
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            const Expanded(child: Text(WhichBillsText.leftToPlace)),
            Text(
              shownMoney(context, left),
              key: const Key('which-bills-left'),
              style: AppTypography.rowAmount(
                left < 0
                    ? theme.colorScheme.error
                    : theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          WhichBillsText.rule,
          style: theme.textTheme.bodySmall!.copyWith(color: colors.textMuted),
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('which-bills-save'),
          onPressed: canSave && widget.choices.bills.isNotEmpty ? _save : null,
          child: const Text(WhichBillsText.save),
        ),
      ],
    );
  }
}

/// "3,000 to place" under [line], the first of [lines] in its category,
/// while a payment there waits to be placed because more than one bill
/// owes (SB-6b). Null otherwise, so it shows once a category.
Widget? toPlaceTagFor(PlanView view, PlanLine line, List<PlanLine> lines) {
  final id = line.categoryId;
  if (view.isClosed || id == null) return null;
  final first = lines.where((l) => l.categoryId == id).firstOrNull;
  if (!identical(first, line)) return null;
  final category = view.review.categories
      .where((c) => c.categoryId == id)
      .firstOrNull;
  if (category == null || category.toPlaceMinor <= 0) return null;
  return Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Builder(
        builder: (context) => PillButton(
          key: Key('to-place-$id'),
          label: WhichBillsText.toPlace(
            shownMoney(context, category.toPlaceMinor),
          ),
          icon: Icons.receipt_long_outlined,
          onPressed: () => showAppSheet<void>(
            context: context,
            builder: (_) =>
                _PaymentsToPlace(month: view.plan.month, categoryId: id),
          ),
        ),
      ),
    ),
  );
}

class _PaymentsToPlace extends ConsumerWidget {
  const _PaymentsToPlace({required this.month, required this.categoryId});

  final YearMonth month;
  final int categoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final payments =
        ref.watch(paymentsToPlaceProvider((month, categoryId))).value ??
        const <LedgerEntry>[];
    final theme = Theme.of(context);
    return SheetBody(
      title: WhichBillsText.toPlaceTitle,
      subtitle: WhichBillsText.toPlaceWhy,
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (i, e) in payments.indexed) ...[
                if (i > 0) const Divider(height: 1),
                ListTile(
                  key: Key('to-place-payment-${e.id}'),
                  title: Text(_payee(e)),
                  subtitle: Text(dayLabel(e.date)),
                  trailing: Text(
                    '−${shownMoney(context, e.amountMinor)}',
                    style: AppTypography.rowAmount(theme.colorScheme.onSurface),
                  ),
                  onTap: () {
                    final navigator = Navigator.of(context);
                    final host = navigator.context;
                    navigator.pop();
                    showWhichBillsSheet(host, id: e.id, at: e.occurredAt);
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

String _payee(LedgerEntry e) => e.payeeName ?? e.counterpartyName ?? 'Payment';

String _key(BillRef bill) => switch (bill) {
  BillRef(recurringId: final r?, :final dueOn?) =>
    'r$r-${dueOn.year}-${dueOn.month}-${dueOn.day}',
  BillRef(:final budgetItemId) => 'i$budgetItemId',
};

/// `20th`, as the approved screen shows a due day.
String _ordinal(CalendarDate date) {
  final d = date.day;
  final suffix = (d % 100 >= 11 && d % 100 <= 13)
      ? 'th'
      : switch (d % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return '$d$suffix';
}
