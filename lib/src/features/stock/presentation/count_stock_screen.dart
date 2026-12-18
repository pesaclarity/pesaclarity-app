import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/clock.dart';
import '../../../domain/enums.dart';
import '../../../domain/stock/stock.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../application/stock_providers.dart';

/// Count stock: what the records say against what is really there. Each
/// difference is kept as spoiled, used, lost or miscounted.
class CountStockScreen extends ConsumerStatefulWidget {
  const CountStockScreen({super.key});

  @override
  ConsumerState<CountStockScreen> createState() => _CountStockScreenState();
}

class _CountStockScreenState extends ConsumerState<CountStockScreen> {
  final _counted = <int, TextEditingController>{};
  final _reasons = <int, CountReason>{};
  var _saving = false;

  @override
  void dispose() {
    for (final c in _counted.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerFor(Item item) => _counted.putIfAbsent(
    item.id,
    () => TextEditingController(text: quantityText(item.stockMilli)),
  );

  int? _difference(Item item) {
    final counted = quantityFrom(_controllerFor(item).text);
    if (counted == null) return null;
    final d = counted - item.stockMilli;
    return d == 0 ? null : d;
  }

  Future<void> _save(List<Item> products) async {
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    try {
      final at = ref.read(clockProvider)();
      final repo = ref.read(stockActionsProvider);
      for (final item in products) {
        final d = _difference(item);
        if (d == null) continue;
        await repo.count(
          item.id,
          countedMilli: item.stockMilli + d,
          reason: _reasonFor(item.id, d),
          at: at,
        );
      }
      navigator.pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static CountReason _defaultReason(int difference) =>
      difference < 0 ? CountReason.spoiled : CountReason.miscounted;

  /// The reason chosen for [itemId], while it fits [difference]: more stock
  /// than the records can only be miscounted.
  CountReason _reasonFor(int itemId, int difference) {
    final chosen = _reasons[itemId];
    if (chosen == null) return _defaultReason(difference);
    if (difference > 0 && chosen != CountReason.miscounted) {
      return CountReason.miscounted;
    }
    return chosen;
  }

  /// Why [item]'s count differs: a menu of spoiled, used, lost or
  /// miscounted when there is less, and miscounted alone when there is more.
  Widget _reasonPicker(Item item) {
    final difference = _difference(item)!;
    final chosen = _reasonFor(item.id, difference);
    final reasons = [
      if (difference < 0) ...[
        (CountReason.spoiled, 'Spoiled'),
        (CountReason.used, 'Used'),
        (CountReason.lost, 'Lost'),
      ],
      (CountReason.miscounted, 'Miscounted'),
    ];
    void choose(CountReason reason) =>
        setState(() => _reasons[item.id] = reason);
    Key rowKey(CountReason reason) => Key('reason-${item.id}-${reason.name}');
    if (reasons.length > 2) {
      return ChoiceMenu<CountReason>(
        key: Key('reason-${item.id}'),
        name: 'Reason',
        options: reasons,
        value: chosen,
        itemKey: rowKey,
        onChanged: choose,
      );
    }
    // As the chosen side of a switch: no fill, the chosen label and its
    // tick in the link red, the others as they are.
    final colors = PesaColors.of(context);
    final labelStyle = Theme.of(context).chipTheme.labelStyle;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (reason, label) in reasons)
          ChoiceChip(
            key: rowKey(reason),
            label: Text(label),
            selected: chosen == reason,
            selectedColor: colors.field,
            checkmarkColor: colors.link,
            labelStyle: chosen == reason
                ? (labelStyle ?? const TextStyle()).copyWith(color: colors.link)
                : null,
            onSelected: (_) => choose(reason),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final items = ref.watch(itemsProvider);
    if (!items.hasValue) {
      return Scaffold(
        appBar: AppBar(title: const Text('Count stock')),
        body: items.hasError
            ? ErrorView(
                'Your stock could not load.',
                onRetry: () => ref.invalidate(itemsProvider),
              )
            : const LoadingView(),
      );
    }
    final products = [
      for (final i in items.value ?? const <Item>[])
        if (i.isProduct) i,
    ];
    final changed = [
      for (final i in products)
        if (_difference(i) != null) i,
    ];

    String amount(Item item, int milliQ) {
      final unit = item.unit;
      final q = quantityText(milliQ.abs());
      return unit == null ? q : '$q ${unitFor(unit, milliQ.abs())}';
    }

    Widget pad(Widget child, {double top = 0}) => Padding(
      padding: EdgeInsets.fromLTRB(ledgerGutter, top, ledgerGutter, 0),
      child: child,
    );

    // Ledger (mockup KCount): a quiet note, then each item on a line with
    // what is there; a difference opens why under its line.
    return Scaffold(
      appBar: AppBar(title: const Text('Count stock')),
      body: ListView(
        padding: ledgerList(context, top: 0),
        children: [
          pad(
            top: 4,
            Text(
              'Type what is really there. The difference is kept as spoiled, '
              'used or lost.',
              style: theme.textTheme.bodyMedium!.copyWith(
                color: colors.textMuted,
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (final (i, item) in products.indexed) ...[
            if (i > 0) const LedgerHair(),
            _CountLine(
              item: item,
              difference: _difference(item),
              amount: amount,
              field: SizedBox(
                width: 96,
                child: TextField(
                  key: Key('count-${item.id}'),
                  controller: _controllerFor(item),
                  textAlign: TextAlign.end,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  style: _difference(item) == null
                      ? null
                      : TextStyle(color: colors.warningOnSoft),
                  decoration: InputDecoration(
                    isDense: true,
                    suffixText: item.unit,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ),
            if (_difference(item) case final d?)
              Padding(
                key: Key('count-why-${item.id}'),
                padding: const EdgeInsets.fromLTRB(
                  ledgerGutter,
                  0,
                  ledgerGutter,
                  14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _reasonPicker(item),
                    const SizedBox(height: 6),
                    Text(
                      _reasonFor(item.id, d) == CountReason.miscounted
                          ? 'The records are corrected, with no cost.'
                          : 'Counts as a cost of '
                                '${formatMoney(Money(costOf(d.abs(), item.averageCostMinor)), withCurrency: false)}'
                                ', so profit stays right.',
                      style: theme.textTheme.bodySmall!.copyWith(
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          pad(
            top: 16,
            FilledButton(
              key: const Key('count-save'),
              onPressed: _saving ? null : () => _save(products),
              child: Text(
                changed.isEmpty
                    ? 'Save the count'
                    : changed.length == 1
                    ? 'Save 1 change'
                    : 'Save ${changed.length} changes',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One item's line: its name, what the records say and how far the count
/// is from it, and the box for what is there.
class _CountLine extends StatelessWidget {
  const _CountLine({
    required this.item,
    required this.difference,
    required this.amount,
    required this.field,
  });

  final Item item;
  final int? difference;
  final String Function(Item item, int milliQ) amount;
  final Widget field;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final d = difference;
    final says = 'Records say ${stockText(item)}';
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ledgerGutter,
          vertical: 10,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: theme.textTheme.bodyLarge!.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    d == null
                        ? '$says · Matches'
                        : '$says · ${amount(item, d)} '
                              '${d < 0 ? 'less' : 'more'}',
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: d == null
                          ? colors.textMuted
                          : colors.warningOnSoft,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            field,
          ],
        ),
      ),
    );
  }
}
