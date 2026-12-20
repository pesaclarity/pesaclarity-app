import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/enums.dart';
import '../../../domain/spaces/business_setup.dart';
import '../../../domain/stock/measure.dart';
import '../../../domain/stock/stock.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/semantic_ids.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../sales/presentation/records_sheets.dart';
import '../../spaces/application/business_setup_providers.dart';
import '../application/stock_providers.dart';
import 'item_sheet.dart';

/// Stock tab (Ledger): what the business sells, products and services,
/// each on a line, under one line saying how the stock stands. A services
/// business calls it Services.
class StockScreen extends ConsumerStatefulWidget {
  const StockScreen({super.key});

  @override
  ConsumerState<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends ConsumerState<StockScreen> {
  ItemKind? _kind;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final hidden = AmountsHidden.of(context);
    final services =
        ref.watch(businessSetupProvider).value?.sells == BusinessSells.services;
    final itemsAsync = ref.watch(itemsProvider);
    final items = itemsAsync.value;
    final shown = [
      for (final i in items ?? const <Item>[])
        if (_kind == null || i.kind == _kind) i,
    ];
    final products = [
      for (final i in items ?? const <Item>[])
        if (i.isProduct) i,
    ];
    final value = products.fold(0, (sum, i) => sum + i.valueMinor);
    final low = products.where((i) => i.isLow).length;

    return Scaffold(
      body: TabBody(
        // Lines run to the screen's edges; each keeps the gutter itself.
        child: ListView(
          padding: EdgeInsets.only(
            top: Layout.tabTop,
            bottom: Layout.tabEnd(context),
          ),
          children: [
            _gutter(
              TabHeader(
                services ? 'Services' : 'Stock',
                semanticsId: SemanticIds.titleStock,
                actions: [
                  if (services) ...[
                    PillButton(
                      key: const Key('services-hours'),
                      label: 'Hours',
                      onPressed: () => context.push(AppRoutes.hours),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (products.isNotEmpty) ...[
                    PillButton(
                      key: const Key('count-stock'),
                      label: 'Count stock',
                      onPressed: () => context.push(AppRoutes.countStock),
                    ),
                    const SizedBox(width: 8),
                  ],
                  AddButton(
                    key: const Key('add-item'),
                    tooltip: 'Add an item',
                    onPressed: () =>
                        showItemSheet(context, servicesOnly: services),
                  ),
                  const AmountsEye(),
                ],
              ),
            ),
            if (itemsAsync.hasError && !itemsAsync.hasValue)
              _gutter(
                ErrorView(
                  services
                      ? 'Your services could not load.'
                      : 'Your stock could not load.',
                  onRetry: () => ref.invalidate(itemsProvider),
                ),
              )
            else if (items == null)
              const LoadingView(inList: true)
            else ...[
              // Ledger: no lead figure here; one muted line says how the
              // stock stands.
              if (products.isNotEmpty)
                _gutter(
                  Text(
                    [
                      if (low > 0) '$low running low',
                      products.length == 1
                          ? '1 item'
                          : '${products.length} items',
                      'worth ${moneyOrHidden(value, hidden: hidden, withCurrency: false)} at cost',
                    ].join(' · '),
                    key: const Key('stock-summary'),
                    style: theme.textTheme.bodySmall!.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ),
              if (!services && items.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    ledgerGutter,
                    12,
                    ledgerGutter,
                    4,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ChoiceMenu<ItemKind?>(
                      key: const Key('stock-kind'),
                      name: 'Show',
                      options: const [
                        (null, 'All'),
                        (ItemKind.product, 'Products'),
                        (ItemKind.service, 'Services'),
                      ],
                      value: _kind,
                      highlight: _kind != null,
                      highlightAs: ChoiceHighlight.text,
                      itemKey: (kind) =>
                          Key('stock-kind-${kind?.name ?? 'all'}'),
                      onChanged: (kind) => setState(() => _kind = kind),
                    ),
                  ),
                ),
              if (items.isEmpty)
                EmptyAction(
                  icon: services
                      ? Icons.design_services_outlined
                      : Icons.inventory_2_outlined,
                  title: services ? 'No services yet' : 'No stock items yet',
                  line: services
                      ? 'What you offer, and your rates.'
                      : 'What you sell from the shelf.',
                  action: services ? 'Add a service' : 'Add item',
                  actionKey: const Key('stock-empty-add'),
                  onAction: () =>
                      showItemSheet(context, servicesOnly: services),
                )
              else
                for (final (i, item) in shown.indexed) ...[
                  if (i > 0) const LedgerHair(),
                  _ItemRow(
                    item,
                    measures:
                        ref.watch(measuresProvider).value?[item.id] ?? const [],
                  ),
                ],
            ],
          ],
        ),
      ),
    );
  }
}

/// [child] inside the gutter, for a part that is not a line.
Widget _gutter(Widget child) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: ledgerGutter),
  child: child,
);

class _ItemRow extends StatelessWidget {
  const _ItemRow(this.item, {required this.measures});

  final Item item;

  /// Other ways it is sold or bought, for how its stock reads.
  final List<Measure> measures;

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    final restock = item.isProduct && item.isLow;
    final sells = item.priceMinor == null
        ? 'Price varies'
        : 'Sells ${priceText(item, (m) => shownMoney(context, m, withCurrency: false))}';
    return LedgerRow(
      key: Key('item-${item.id}'),
      onTap: () => context.push(AppRoutes.item(item.id)),
      title: item.name,
      subtitle: [
        if (item.isLow) 'Low',
        if (!item.isProduct) 'Service',
        sells,
        if (item.isProduct)
          'costs ${shownMoney(context, item.averageCostMinor, withCurrency: false)}',
      ].join(' · '),
      // A quantity, in the warning colour while it runs low.
      value: item.isProduct
          ? stockInMeasures(
                  item.stockMilli,
                  unit: item.unit,
                  measures: measures,
                ) ??
                stockText(item)
          : null,
      valueColor: item.isLow ? colors.warningOnSoft : null,
      // Running low: restock it from here, without opening it first.
      chevron: !restock,
      trailing: restock
          ? Padding(
              padding: const EdgeInsetsDirectional.only(start: 10),
              child: LedgerChip(
                key: Key('item-bought-${item.id}'),
                label: 'Bought',
                onPressed: () => showBoughtSheet(context, itemId: item.id),
              ),
            )
          : null,
    );
  }
}
