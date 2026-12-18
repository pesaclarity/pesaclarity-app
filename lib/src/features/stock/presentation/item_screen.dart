import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/enums.dart';
import '../../../domain/stock/measure.dart';
import '../../../domain/stock/stock.dart';
import '../../../domain/time/calendar.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../../sales/presentation/records_sheets.dart';
import '../application/stock_providers.dart';
import 'measure_sheet.dart';

String _plain(BuildContext context, int minor) =>
    shownMoney(context, minor, withCurrency: false);

/// One item: stock now and how long it lasts, price, cost and profit, and
/// its history of sales, restocks and counts.
class ItemScreen extends ConsumerWidget {
  const ItemScreen({required this.itemId, super.key});

  final int itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = PesaColors.of(context);
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final items = ref.watch(itemsProvider);
    final item = items.value?.where((i) => i.id == itemId).firstOrNull;
    final moves = ref.watch(itemMovesProvider(itemId)).value ?? const [];
    final pace = ref.watch(itemPaceProvider(itemId)).value ?? 0;
    if (item == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Item')),
        body: items.hasError && !items.hasValue
            ? ErrorView(
                'This item could not load.',
                onRetry: () => ref.invalidate(itemsProvider),
              )
            : const LoadingView(),
      );
    }
    final measures = ref.watch(measuresProvider).value?[itemId] ?? const [];
    final days = daysLeft(item, soldMilliPerDay: pace);
    final unit = item.unit;
    final per = unit == null ? 'each' : 'per $unit';
    final weekStart = today.addDays(-6).startInstant;
    final week = [
      for (final m in moves)
        if (m.kind == StockMoveKind.sold && !m.at.isBefore(weekStart)) m,
    ];
    final soldWeek = week.fold(0, (sum, m) => sum - m.quantityMilli);
    // Sold several ways, the week's takings are not one price times one
    // amount.
    final weekAmount = item.priceMinor == null || measures.any((m) => m.sells)
        ? null
        : costOf(soldWeek, item.priceMinor!);

    final standing = [
      if (item.isLow) 'Running low',
      if (days != null)
        days == 0
            ? 'Sold out at your usual pace'
            : days == 1
            ? 'About 1 day left at your usual pace'
            : 'About $days days left at your usual pace',
    ].join(' · ');

    return Scaffold(
      appBar: AppBar(
        title: Text(item.name),
        actions: const [AmountsEye(), SizedBox(width: 8)],
      ),
      // Ledger (mockup KItem): what is in stock as the one figure, Restock
      // and Count as chips, the item's details as lines, then its history.
      body: ListView(
        padding: ledgerList(context, top: 0),
        children: [
          if (item.isProduct) ...[
            LedgerHero(
              key: const Key('item-in-stock'),
              label: 'In stock',
              text:
                  stockInMeasures(
                    item.stockMilli,
                    unit: unit,
                    measures: measures,
                  ) ??
                  stockText(item),
              caption: standing.isEmpty ? null : standing,
            ),
            LedgerChips(
              children: [
                LedgerChip(
                  key: const Key('item-restock'),
                  label: 'Restock',
                  primary: true,
                  onPressed: () => showBoughtSheet(context, itemId: item.id),
                ),
                LedgerChip(
                  key: const Key('item-count'),
                  label: 'Count',
                  onPressed: () => context.push(AppRoutes.countStock),
                ),
              ],
            ),
          ],
          const LedgerSection('Details'),
          LedgerRow(
            title: 'Sells for',
            subtitle: per,
            value: item.priceMinor == null
                ? 'Varies'
                : _plain(context, item.priceMinor!),
          ),
          for (final m in measures) ...[
            const LedgerHair(),
            LedgerRow(
              key: Key('item-way-${m.id}'),
              title: m.name,
              subtitle: m.isPack
                  ? '${m.bases ~/ m.units} '
                        '${unitFor(unit!.toLowerCase(), 2 * milli)}'
                  : '${m.units ~/ m.bases} in a ${unit!.toLowerCase()}',
              value: m.priceMinor == null
                  ? 'Bought only'
                  : _plain(context, m.priceMinor!),
              onTap: () => _way(context, ref, item, existing: m),
            ),
          ],
          if (item.isProduct && unit != null) ...[
            const LedgerHair(),
            LedgerRow(
              key: const Key('item-add-way'),
              icon: Icons.add,
              title: 'Sell it another way',
              chevron: false,
              onTap: () => _way(context, ref, item),
            ),
          ],
          if (item.isProduct) ...[
            const LedgerHair(),
            LedgerRow(
              title: 'Costs you',
              subtitle: 'Average of what you paid',
              value: _plain(context, item.averageCostMinor),
            ),
            if (item.profitPerUnitMinor case final profit?) ...[
              const LedgerHair(),
              LedgerRow(
                title: unit == null ? 'Profit each' : 'Profit per $unit',
                value: _plain(context, profit),
                valueColor: colors.successText,
              ),
            ],
            const LedgerHair(),
            LedgerRow(
              title: 'Sold this week',
              subtitle: unit == null
                  ? quantityText(soldWeek)
                  : '${quantityText(soldWeek)} ${unitFor(unit, soldWeek)}',
              value: weekAmount == null ? null : _plain(context, weekAmount),
            ),
          ],
          if (moves.isNotEmpty) ...[
            const LedgerSection('History'),
            for (final (i, m) in moves.take(_historyLength).indexed) ...[
              if (i > 0) const LedgerHair(),
              _MoveRow(m, item: item, today: today),
            ],
          ],
        ],
      ),
    );
  }
}

/// Adds a way to sell [item], or changes or stops [existing].
Future<void> _way(
  BuildContext context,
  WidgetRef ref,
  Item item, {
  Measure? existing,
}) async {
  final draft = await showMeasureSheet(
    context,
    item: item.name,
    unit: item.unit!,
    unitPriceMinor: item.priceMinor,
    existing: existing == null
        ? null
        : MeasureDraft(
            name: existing.name,
            units: existing.units,
            bases: existing.bases,
            priceMinor: existing.priceMinor,
          ),
  );
  if (draft == null) return;
  final stock = ref.read(stockActionsProvider);
  if (existing == null) {
    await stock.addMeasure(
      item.id,
      name: draft.name,
      units: draft.units,
      bases: draft.bases,
      priceMinor: draft.priceMinor,
    );
  } else if (draft.removed) {
    await stock.removeMeasure(existing.id);
  } else {
    await stock.updateMeasure(
      Measure(
        id: existing.id,
        itemId: item.id,
        name: draft.name,
        units: draft.units,
        bases: draft.bases,
        priceMinor: draft.priceMinor,
      ),
    );
  }
  ref.invalidate(measuresProvider);
}

/// How many moves the history shows.
const _historyLength = 30;

class _MoveRow extends StatelessWidget {
  const _MoveRow(this.m, {required this.item, required this.today});

  final StockMove m;
  final Item item;
  final CalendarDate today;

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final unit = item.unit;
    final q = quantityText(m.quantityMilli.abs());
    final amount = unit == null
        ? q
        : '$q ${unitFor(unit, m.quantityMilli.abs())}';
    final perUnit = m.quantityMilli == 0
        ? 0
        : (m.costMinor * milli / m.quantityMilli.abs()).round();
    final title = switch (m.kind) {
      StockMoveKind.opening => 'Stock at the start',
      StockMoveKind.sold => 'Sold',
      StockMoveKind.restocked =>
        'Restocked at ${_plain(context, perUnit)}'
            '${unit == null ? ' each' : ' / $unit'}',
      StockMoveKind.counted =>
        'Counted · ${switch (m.reason) {
          CountReason.spoiled => 'spoiled',
          CountReason.used => 'used',
          CountReason.lost => 'lost',
          CountReason.miscounted || null => 'miscounted',
        }}',
    };
    final up = m.quantityMilli > 0;
    return LedgerRow(
      title: title,
      subtitle: dayHeading(CalendarDate.local(m.at), today: today),
      value: '${up ? '+' : '-'}$amount',
      valueColor: up ? colors.successText : null,
    );
  }
}
