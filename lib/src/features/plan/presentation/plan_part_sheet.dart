import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/categories/category_info.dart';
import '../../../domain/plan/plan_inputs.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_fields.dart';
import '../application/plan_providers.dart';

/// A part of a day-to-day budget: a monthly amount for one of its
/// subcategories. Parts only split what the budget plans; they never add
/// to it, so Safe to spend is unchanged.

/// Adds a part to [budgetId] in [month], or edits [part] from [month] on.
/// [free] are the budget's subcategories with no part yet; [suggestMinor]
/// fills the amount of a new part.
Future<void> showPartSheet(
  BuildContext context, {
  required YearMonth month,
  required int budgetId,
  required List<CategoryInfo> free,
  required bool first,
  BudgetPart? part,
  String? partName,
  int suggestMinor = 0,
}) => showAppSheet<void>(
  context: context,
  builder: (_) => _PartForm(
    month: month,
    budgetId: budgetId,
    free: free,
    first: first,
    part: part,
    partName: partName,
    suggestMinor: suggestMinor,
  ),
);

class _PartForm extends StatefulWidget {
  const _PartForm({
    required this.month,
    required this.budgetId,
    required this.free,
    required this.first,
    required this.suggestMinor,
    this.part,
    this.partName,
  });

  final YearMonth month;
  final int budgetId;
  final List<CategoryInfo> free;
  final bool first;
  final BudgetPart? part;
  final String? partName;
  final int suggestMinor;

  @override
  State<_PartForm> createState() => _PartFormState();
}

class _PartFormState extends State<_PartForm> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  late final _amount = TextEditingController(
    text: AmountField.textOf(widget.part?.amountMinor ?? widget.suggestMinor),
  );

  /// The chosen subcategory; null for a new one.
  late int? _sub = widget.free.firstOrNull?.id;
  String? _taken;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final part = widget.part;
    final theme = Theme.of(context);
    return Form(
      key: _formKey,
      child: SheetBody(
        title: part != null
            ? widget.partName
            : widget.first
            ? 'Break down'
            : 'Add part',
        children: [
          if (part == null) ...[
            if (widget.free.isNotEmpty) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in widget.free)
                    ChoiceChip(
                      key: Key('plan-part-sub-${c.id}'),
                      label: Text(c.name),
                      selected: _sub == c.id,
                      onSelected: (_) => setState(() => _sub = c.id),
                    ),
                  ChoiceChip(
                    key: const Key('plan-part-new'),
                    label: const Text('New'),
                    selected: _sub == null,
                    onSelected: (_) => setState(() => _sub = null),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
            if (_sub == null) ...[
              LabeledField(
                label: 'Name',
                child: TextFormField(
                  key: const Key('plan-part-name'),
                  controller: _name,
                  textCapitalization: TextCapitalization.sentences,
                  maxLength: 60,
                  decoration: InputDecoration(errorText: _taken),
                  onChanged: (_) {
                    if (_taken != null) setState(() => _taken = null);
                  },
                  validator: (v) => (v ?? '').trim().isEmpty
                      ? 'Enter a name, such as Uber.'
                      : null,
                ),
              ),
              const SizedBox(height: 8),
            ],
          ],
          AmountField(
            key: const Key('plan-part-amount'),
            controller: _amount,
            label: 'A month',
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('plan-part-save'),
            onPressed: _saving ? null : _save,
            child: const Text('Save'),
          ),
          if (part != null) ...[
            const SizedBox(height: 8),
            TextButton(
              key: const Key('plan-part-remove'),
              onPressed: _saving ? null : _remove,
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
              ),
              child: const Text('Remove part'),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final container = ProviderScope.containerOf(context, listen: false);
    final actions = container.read(planActionsProvider);
    final amount = AmountField.amountFrom(_amount.text)!;
    final part = widget.part;
    final sub = _sub;
    try {
      if (part != null) {
        await actions.savePart(
          id: part.id,
          categoryId: part.categoryId,
          amountMinor: amount,
          month: widget.month,
        );
      } else if (sub != null) {
        await actions.savePart(
          categoryId: sub,
          amountMinor: amount,
          month: widget.month,
        );
      } else {
        await actions.addPart(
          budgetId: widget.budgetId,
          name: _name.text.trim(),
          amountMinor: amount,
          month: widget.month,
        );
      }
    } on PartNameTaken catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _taken = 'Another category is called ${e.name}.';
      });
      return;
    }
    _done(container);
  }

  Future<void> _remove() async {
    setState(() => _saving = true);
    final container = ProviderScope.containerOf(context, listen: false);
    await container
        .read(planActionsProvider)
        .removePart(widget.part!.id!, from: widget.month);
    _done(container);
  }

  void _done(ProviderContainer container) {
    refreshPlanIn(container);
    if (mounted) Navigator.of(context).pop();
  }
}
