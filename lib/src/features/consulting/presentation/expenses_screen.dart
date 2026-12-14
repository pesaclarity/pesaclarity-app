import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/clock.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_formats.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/beside_or_under.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/expense_providers.dart';
import '../application/timesheet_providers.dart';
import 'time_entry_sheet.dart' show ClientPicker;

String _money(int minor, String code) =>
    formatMoney(Money(minor, currency: code), alwaysShowMinorUnits: true);

/// Reimbursable expenses (mockup 13): the supplier original as given, what
/// the client reimburses as typed in the invoice currency, and where each
/// one is: recorded, approved, on a draft or billed.
class ExpensesScreen extends ConsumerWidget {
  const ExpensesScreen({this.clientId, super.key});

  final int? clientId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(expensesProvider(clientId));
    final list = loaded.value;
    final theme = Theme.of(context);
    final totals = <String, int>{};
    for (final e in list ?? const <ExpenseView>[]) {
      final c = e.reimbursedCurrency;
      if (c != null) totals[c] = (totals[c] ?? 0) + e.reimbursedMinor!;
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Expenses'),
        actions: [
          AddButton(
            key: const Key('expenses-add'),
            tooltip: 'Add an expense',
            onPressed: () => showAppSheet<void>(
              context: context,
              builder: (_) => ExpenseSheet(clientId: clientId),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: list == null
          ? loaded.hasError
                ? ErrorView(
                    'Your expenses could not load.',
                    onRetry: () => ref.invalidate(expensesProvider(clientId)),
                  )
                : const LoadingView()
          : ListView(
              padding: Layout.screenList(context),
              children: [
                if (list.isEmpty)
                  const EmptyNote(
                    'Costs you pass on to a client show here. Tap + to add '
                    'one.',
                  )
                else
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Layout.cardPadding,
                            ),
                            child: Text(
                              'REIMBURSABLES',
                              style: theme.textTheme.labelMedium,
                            ),
                          ),
                          for (final e in list) _ExpenseTile(e),
                          for (final MapEntry(key: c, value: v)
                              in totals.entries)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: Layout.cardPadding,
                              ),
                              child: LabelValueRow(
                                label: 'Total approved',
                                strong: true,
                                value: _money(v, c),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _ExpenseTile extends StatelessWidget {
  const _ExpenseTile(this.e);
  final ExpenseView e;

  @override
  Widget build(BuildContext context) {
    final reimbursed = e.reimbursedMinor;
    return ListTile(
      key: Key('expense-${e.id}'),
      title: BesideOrUnder(
        gap: 8,
        lead: Text(e.supplier),
        end: Text(
          reimbursed == null
              ? _money(e.amountMinor, e.currency)
              : _money(reimbursed, e.reimbursedCurrency!),
        ),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${shortDate(e.spentOn)} · ${_money(e.amountMinor, e.currency)} '
              'original',
            ),
            Tag(
              e.stage == ExpenseStage.billed && e.invoiceNumber != null
                  ? 'Billed · ${e.invoiceNumber}'
                  : e.stage.label,
              tone: e.stage == ExpenseStage.recorded
                  ? Tone.warning
                  : Tone.success,
            ),
            Tag(
              basisLabel(e.basis),
              key: Key('expense-basis-${e.id}'),
              tone: e.basis == null ? Tone.warning : Tone.info,
            ),
          ],
        ),
      ),
      onTap:
          e.stage == ExpenseStage.recorded || e.stage == ExpenseStage.approved
          ? () => showAppSheet<void>(
              context: context,
              builder: (_) => ApproveExpenseSheet(e),
            )
          : null,
    );
  }
}

/// The supplier original, as given; a likely second claim is shown before
/// it is saved.
class ExpenseSheet extends ConsumerStatefulWidget {
  const ExpenseSheet({this.clientId, super.key});
  final int? clientId;

  @override
  ConsumerState<ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends ConsumerState<ExpenseSheet> {
  late int? _client = widget.clientId;
  final _supplier = TextEditingController();
  final _amount = TextEditingController();
  final _tax = TextEditingController();
  final _currency = TextEditingController(text: 'USD');
  CalendarDate? _day;
  List<ExpenseView>? _same;

  @override
  void dispose() {
    for (final c in [_supplier, _amount, _tax, _currency]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _code => _currency.text.trim().toUpperCase();

  Future<void> _save({required bool checked}) async {
    final clients = ref.read(consultingClientsProvider).value ?? const [];
    final client = _client ?? clients.firstOrNull?.id;
    final amount = parseMoneyMinor(_amount.text, currency: _code);
    final day = _day ?? CalendarDate.local(ref.read(clockProvider)());
    if (client == null || amount == null) return;
    final actions = ref.read(expensesActionsProvider);
    if (!checked) {
      final same = await actions.sameAs(
        supplier: _supplier.text,
        spentOn: day,
        amountMinor: amount,
        currency: _code,
      );
      if (same.isNotEmpty) {
        setState(() => _same = same);
        return;
      }
    }
    await actions.add(
      clientId: client,
      supplier: _supplier.text,
      spentOn: day,
      amountMinor: amount,
      currency: _code,
      taxMinor: _tax.text.trim().isEmpty
          ? 0
          : parseMoneyMinor(_tax.text, currency: _code) ?? 0,
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final clients = ref.watch(consultingClientsProvider).value ?? const [];
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final amount = parseMoneyMinor(_amount.text, currency: _code);
    final ok =
        _supplier.text.trim().isNotEmpty &&
        amount != null &&
        RegExp(r'^[A-Z]{3}$').hasMatch(_code);
    final same = _same;
    return SheetBody(
      title: 'Expense',
      subtitle: 'The supplier original, as given',
      children: [
        if (same != null && same.isNotEmpty) ...[
          _Duplicate(same.first),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: Layout.minTouch,
            child: OutlinedButton(
              key: const Key('expense-not-duplicate'),
              onPressed: () => _save(checked: true),
              child: const Text('Not a duplicate, save', maxLines: 1),
            ),
          ),
          const SizedBox(height: 16),
        ],
        ClientPicker(
          key: const Key('expense-client'),
          clients: clients,
          value: _client ?? clients.firstOrNull?.id,
          onChanged: (v) => setState(() => _client = v),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('expense-supplier'),
          controller: _supplier,
          decoration: const InputDecoration(labelText: 'Supplier'),
          onChanged: (_) => setState(() => _same = null),
        ),
        const SizedBox(height: 12),
        DateField(
          label: 'Original date',
          value: _day ?? today,
          firstDate: CalendarDate(today.year - 5, 1, 1),
          lastDate: today,
          onChanged: (d) => setState(() {
            _day = d;
            _same = null;
          }),
        ),
        const SizedBox(height: 12),
        BesideOrUnder(
          gap: 12,
          lead: TextField(
            key: const Key('expense-amount'),
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Amount'),
            onChanged: (_) => setState(() => _same = null),
          ),
          leadMinWidth: 120,
          end: SizedBox(
            width: 96,
            child: TextField(
              key: const Key('expense-currency'),
              controller: _currency,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(labelText: 'Currency'),
              onChanged: (_) => setState(() => _same = null),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('expense-tax'),
          controller: _tax,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Tax part (optional)'),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: Layout.minTouch,
          child: FilledButton(
            key: const Key('expense-save'),
            onPressed: ok && same == null ? () => _save(checked: false) : null,
            child: const Text('Save', maxLines: 1),
          ),
        ),
      ],
    );
  }
}

class _Duplicate extends StatelessWidget {
  const _Duplicate(this.e);
  final ExpenseView e;

  @override
  Widget build(BuildContext context) {
    final where = switch (e.stage) {
      ExpenseStage.billed => ' on ${e.invoiceNumber ?? 'an invoice'}',
      ExpenseStage.onDraft => ' on a draft invoice',
      _ => '',
    };
    return Container(
      key: const Key('expense-duplicate'),
      padding: const EdgeInsets.all(Layout.cardPadding),
      decoration: BoxDecoration(
        border: Border.all(color: PesaColors.of(context).warning),
        borderRadius: BorderRadius.circular(Layout.panelRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Already claimed?',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Same supplier, day and amount '
            '${_money(e.amountMinor, e.currency)}$where.',
          ),
        ],
      ),
    );
  }
}

/// What the client reimburses for an expense, typed in the invoice
/// currency from the amount the client approved. No rate is assumed.
class ApproveExpenseSheet extends ConsumerStatefulWidget {
  const ApproveExpenseSheet(this.expense, {super.key});
  final ExpenseView expense;

  @override
  ConsumerState<ApproveExpenseSheet> createState() =>
      _ApproveExpenseSheetState();
}

class _ApproveExpenseSheetState extends ConsumerState<ApproveExpenseSheet> {
  late final _amount = TextEditingController(
    text: widget.expense.reimbursedMinor == null
        ? ''
        : formatMoney(
            Money(
              widget.expense.reimbursedMinor!,
              currency: widget.expense.reimbursedCurrency,
            ),
            withCurrency: false,
            alwaysShowMinorUnits: true,
          ),
  );
  String? _currency;
  late String? _basis = widget.expense.basis;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.expense;
    final clients = ref.watch(consultingClientsProvider).value ?? const [];
    final clientCurrency = clients
        .where((c) => c.id == e.clientId)
        .firstOrNull
        ?.currency;
    final code =
        _currency ?? e.reimbursedCurrency ?? clientCurrency ?? e.currency;
    final amount = parseMoneyMinor(_amount.text, currency: code);
    return SheetBody(
      title: e.supplier,
      subtitle: '${_money(e.amountMinor, e.currency)} original',
      children: [
        TextField(
          key: const Key('approve-amount'),
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Reimbursement',
            suffixText: code,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        const Text(
          'In the invoice currency, typed from the client-approved amount. '
          'No rate is assumed.',
        ),
        const SizedBox(height: 16),
        Text(
          'How is it recovered?',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final b in const ['on_behalf', 'principal'])
              ChoiceChip(
                key: Key('basis-$b'),
                label: Text(basisLabel(b)),
                selected: _basis == b,
                onSelected: (_) => setState(() => _basis = b),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(switch (_basis) {
          'on_behalf' =>
            'A disbursement: it clears what the client owes you back and is '
                'never income.',
          'principal' =>
            'Part of your sales: the recovery is income and the cost is '
                'your expense.',
          _ =>
            'Not set yet. Until you say, the Books hold it apart as '
                '"to classify", never as income.',
        }),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: Layout.minTouch,
          child: FilledButton(
            key: const Key('approve-save'),
            onPressed: amount == null
                ? null
                : () async {
                    final actions = ref.read(expensesActionsProvider);
                    await actions.approve(
                      e.id,
                      amountMinor: amount,
                      currency: code,
                    );
                    if (_basis case final b? when b != e.basis) {
                      await actions.setBasis(e.id, b);
                    }
                    if (context.mounted) Navigator.of(context).pop();
                  },
            child: Text('Approve ${_money(amount ?? 0, code)}', maxLines: 1),
          ),
        ),
      ],
    );
  }
}
