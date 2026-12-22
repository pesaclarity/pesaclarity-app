import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/plan/month_plan.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/states.dart';
import '../application/plan_providers.dart';

/// Moving money between day-to-day budgets, for one month only: the
/// repeating budgets are not changed, and the day-to-day total stays the
/// same, so Safe to spend does too.

/// A day-to-day budget money can come from: what is left in it.
class MoveSource {
  const MoveSource({
    required this.categoryId,
    required this.name,
    required this.spareMinor,
  });

  final int categoryId;
  final String name;
  final int spareMinor;
}

/// Moves [amountMinor] from [from] to [toCategoryId] in [month], then says
/// so with Undo.
Future<void> moveMoney(
  BuildContext context, {
  required YearMonth month,
  required MoveSource from,
  required int toCategoryId,
  required int amountMinor,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final text =
      'Moved ${shownMoney(context, amountMinor, withCurrency: false)} '
      'from ${from.name}';
  final actions = container.read(planActionsProvider);
  final id = await actions.moveBetweenBudgets(
    month: month,
    fromCategoryId: from.categoryId,
    toCategoryId: toCategoryId,
    amountMinor: amountMinor,
  );
  refreshPlanIn(container);
  showNoteOn(
    messenger,
    text,
    action: 'Undo',
    onAction: () async {
      await actions.undoMove(id);
      refreshPlanIn(container);
    },
  );
}

/// Adjust a budget: change its total for [month], or move money into it
/// from another day-to-day budget. [totalMinor] starts the total, as
/// "Raise the limit" does with what was spent.
Future<void> showAdjustSheet(
  BuildContext context, {
  required YearMonth month,
  required int categoryId,
  required String name,
  required int plannedMinor,
  required List<PlanLine> lines,
  required List<MoveSource> sources,
  int? totalMinor,
  int? moveMinor,
}) => showAppSheet<void>(
  context: context,
  builder: (_) => _MoveForm(
    month: month,
    toCategoryId: categoryId,
    toName: name,
    sources: sources,
    amountMinor: moveMinor,
    total: _Total(plannedMinor, lines, totalMinor ?? plannedMinor),
  ),
);

/// What changing a budget's total starts from.
class _Total {
  const _Total(this.plannedMinor, this.lines, this.startMinor);

  final int plannedMinor;
  final List<PlanLine> lines;
  final int startMinor;
}

/// The sheet: which budget the money comes from, and how much.
Future<void> showMoveSheet(
  BuildContext context, {
  required YearMonth month,
  required int toCategoryId,
  required String toName,
  required List<MoveSource> sources,
  int? amountMinor,
}) => showAppSheet<void>(
  context: context,
  builder: (_) => _MoveForm(
    month: month,
    toCategoryId: toCategoryId,
    toName: toName,
    sources: sources,
    amountMinor: amountMinor,
  ),
);

class _MoveForm extends StatefulWidget {
  const _MoveForm({
    required this.month,
    required this.toCategoryId,
    required this.toName,
    required this.sources,
    this.amountMinor,
    this.total,
  });

  final YearMonth month;
  final int toCategoryId;
  final String toName;
  final List<MoveSource> sources;
  final int? amountMinor;

  /// Set when the sheet can also change the budget's total (Adjust).
  final _Total? total;

  @override
  State<_MoveForm> createState() => _MoveFormState();
}

class _MoveFormState extends State<_MoveForm> {
  final _formKey = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: AmountField.textOf(widget.amountMinor ?? 0),
  );
  late MoveSource? _from = widget.sources.firstOrNull;
  late final _totalText = TextEditingController(
    text: AmountField.textOf(widget.total?.startMinor ?? 0),
  );
  late bool _changeTotal = widget.total != null;
  String? _totalError;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _totalText.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final from = _from;
    final total = widget.total;
    return Form(
      key: _formKey,
      child: SheetBody(
        title: total != null && _changeTotal
            ? widget.toName
            : 'Move to ${widget.toName}',
        subtitle: 'This month only',
        children: [
          if (total != null) ...[
            SegmentedButton<bool>(
              key: const Key('plan-adjust-mode'),
              segments: const [
                ButtonSegment(value: true, label: Text('Change the total')),
                ButtonSegment(value: false, label: Text('Move from another')),
              ],
              selected: {_changeTotal},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => _changeTotal = v.first),
            ),
            const SizedBox(height: 16),
          ],
          if (total != null && _changeTotal) ...[
            AmountField(
              key: const Key('plan-adjust-total'),
              controller: _totalText,
              label: 'Total',
              allowZero: true,
              requireAmount: true,
            ),
            if (_totalError case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error,
                  key: const Key('plan-adjust-error'),
                  style: Theme.of(context).textTheme.bodySmall!
                      .copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 24),
            FilledButton(
              key: const Key('plan-adjust-save'),
              onPressed: _saving ? null : _saveTotal,
              child: const Text('Save'),
            ),
          ] else if (widget.sources.isEmpty)
            const EmptyNote('No other budget has money left.')
          else ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in widget.sources)
                  ChoiceChip(
                    key: Key('plan-move-from-${s.categoryId}'),
                    label: Text(
                      '${s.name} · '
                      '${shownMoney(context, s.spareMinor, withCurrency: false)}'
                      ' left',
                    ),
                    selected: from?.categoryId == s.categoryId,
                    onSelected: (_) => setState(() => _from = s),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            AmountField(
              key: const Key('plan-move-amount'),
              controller: _amount,
              label: 'Amount',
              maxMinor: from?.spareMinor,
            ),
            const SizedBox(height: 24),
            FilledButton(
              key: const Key('plan-move-save'),
              onPressed: _saving || from == null ? null : _save,
              child: const Text('Move'),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _saveTotal() async {
    if (!_formKey.currentState!.validate()) return;
    final total = widget.total!;
    final next = AmountField.amountFrom(_totalText.text) ?? 0;
    setState(() => _saving = true);
    final container = ProviderScope.containerOf(context, listen: false);
    final changed = await container
        .read(planActionsProvider)
        .changeTotal(
          month: widget.month,
          categoryId: widget.toCategoryId,
          plannedMinor: total.plannedMinor,
          totalMinor: next,
          lines: total.lines,
        );
    if (!mounted) return;
    if (!changed) {
      final floor =
          total.plannedMinor -
          (total.lines
                  .where((l) => l.name == extraLineName)
                  .firstOrNull
                  ?.amountMinor ??
              0);
      setState(() {
        _saving = false;
        _totalError =
            'Under ${shownMoney(context, floor, withCurrency: false)}, '
            'edit its lines.';
      });
      return;
    }
    refreshPlanIn(container);
    Navigator.of(context).pop();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    await moveMoney(
      context,
      month: widget.month,
      from: _from!,
      toCategoryId: widget.toCategoryId,
      amountMinor: AmountField.amountFrom(_amount.text)!,
    );
    if (mounted) Navigator.of(context).pop();
  }
}
