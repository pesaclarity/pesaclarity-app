import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/books/business_month.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/format/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/hero_figure_card.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../business_insights/application/business_report_providers.dart';

/// What Business Home says when its month could not be read.
const businessMonthNotRead = "Couldn't read this month. Nothing was changed.";

/// This month on Business Home (HX-38, HX-39): revenue, large, on accrual;
/// a card with revenue, cost of sales, expenses and profit from the books'
/// profit and loss, which add up exactly; and a card with the cash that
/// came in and what customers owe on the books.
class BusinessMonthCards extends ConsumerWidget {
  const BusinessMonthCards({required this.today, this.onTap, super.key});

  final CalendarDate today;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(businessMonthProvider);
    return switch (read) {
      AsyncData(:final value) => _Month(value, today: today, onTap: onTap),
      AsyncError() => const HeroFigureCard(
        key: Key('business-revenue'),
        label: 'Revenue',
        caption: businessMonthNotRead,
        showEye: false,
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

class _Month extends StatelessWidget {
  const _Month(this.month, {required this.today, this.onTap});

  final BusinessMonth month;
  final CalendarDate today;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = PesaColors.of(context);
    String money(int minor) => shownMoney(context, minor);
    Widget row(
      String key,
      String label,
      int minor, {
      String? detail,
      bool strong = false,
      Color? color,
    }) => LabelValueRow(
      key: Key(key),
      label: label,
      detail: detail,
      value: money(minor),
      strong: strong,
      valueColor: color,
    );
    Widget card(List<Widget> rows) => Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Layout.cardPadding,
          vertical: 8,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroFigureCard(
          key: const Key('business-revenue'),
          label: 'Revenue',
          figure: shownMoney(context, month.revenueMinor, withCurrency: true),
          caption:
              '${monthName(today.yearMonth)} · counted when sold or '
              'invoiced',
          showEye: false,
          onTap: onTap,
        ),
        const SizedBox(height: Layout.cardGap),
        card([
          row('business-pnl-revenue', 'Revenue', month.revenueMinor),
          row(
            'business-pnl-cost-of-sales',
            'Cost of sales',
            -month.costOfSalesMinor,
          ),
          row(
            'business-pnl-expenses',
            'Expenses',
            -month.expensesMinor,
            detail: month.topExpenses.isEmpty
                ? null
                : month.topExpenses.join(', '),
          ),
          const Divider(height: 1),
          row(
            'business-pnl-profit',
            'Profit',
            month.profitMinor,
            strong: true,
            color: month.profitMinor < 0 ? colors.warning : null,
          ),
        ]),
        const SizedBox(height: Layout.cardGap),
        card([
          row(
            'business-cash-received',
            'Cash received',
            month.cashReceivedMinor,
            detail: 'Money in this month',
          ),
          row(
            'business-owed-to-you',
            'Owed to you',
            month.owedToYouMinor,
            detail: 'Unpaid invoices',
          ),
        ]),
      ],
    );
  }
}
