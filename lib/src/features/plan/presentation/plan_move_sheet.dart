import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
  });

  final YearMonth month;
  final int toCategoryId;
  final String toName;
  final List<MoveSource> sources;
  final int? amountMinor;

  @override
  State<_MoveForm> createState() => _MoveFormState();
}

class _MoveFormState extends State<_MoveForm> {
  final _formKey = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: AmountField.textOf(widget.amountMinor ?? 0),
  );
  late MoveSource? _from = widget.sources.firstOrNull;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final from = _from;
    return Form(
      key: _formKey,
      child: SheetBody(
        title: 'Move to ${widget.toName}',
        subtitle: 'This month only',
        children: [
          if (widget.sources.isEmpty)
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
