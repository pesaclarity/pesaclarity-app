import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/ledger_lines.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/pesa_colors.dart';
import '../application/plan_providers.dart';

/// A budget's history: the months before [month] as Plan showed them, and
/// what changed it in [month]. Read only.
Future<void> showBudgetHistory(
  BuildContext context, {
  required YearMonth month,
  required int categoryId,
  required String name,
  required String Function(int categoryId) nameOf,
}) => showAppSheet<void>(
  context: context,
  builder: (_) => _History(
    month: month,
    categoryId: categoryId,
    name: name,
    nameOf: nameOf,
  ),
);

class _History extends ConsumerWidget {
  const _History({
    required this.month,
    required this.categoryId,
    required this.name,
    required this.nameOf,
  });

  final YearMonth month;
  final int categoryId;
  final String name;
  final String Function(int categoryId) nameOf;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(budgetHistoryProvider((month, categoryId)));
    final error = Theme.of(context).colorScheme.error;
    String money(int minor) =>
        shownMoney(context, minor.abs(), withCurrency: false);
    return SheetBody(
      key: const Key('plan-history'),
      title: name,
      subtitle: 'History',
      children: switch (history) {
        AsyncValue(hasValue: true, :final value?) => [
          const _Cap('Past months'),
          if (value.months.isEmpty)
            const EmptyNote('No past months yet.')
          else
            for (final m in value.months)
              LedgerAmountLine(
                monthLabel(m.month),
                '${money(m.actualMinor)} of ${money(m.plannedMinor)}',
                key: Key('plan-history-${m.month.key}'),
                valueColor: m.actualMinor > m.plannedMinor ? error : null,
              ),
          _Cap('Changes in ${monthLabel(month)}'),
          if (value.changes.isEmpty)
            const EmptyNote('No changes.')
          else
            for (final c in value.changes)
              LedgerAmountLine(
                switch (c.movedWithCategoryId) {
                  final other? when c.changeMinor > 0 =>
                    'From ${nameOf(other)}',
                  final other? => 'To ${nameOf(other)}',
                  null => 'Total changed',
                },
                '${c.changeMinor > 0 ? '+' : '−'}${money(c.changeMinor)}',
                detail: dayLabel(
                  CalendarDate.local(c.at),
                  thisYear: month.year,
                ),
              ),
        ],
        AsyncError() => [const EmptyNote('History could not load.')],
        _ => [const LoadingView(inList: true)],
      },
    );
  }
}

class _Cap extends StatelessWidget {
  const _Cap(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 4),
    child: Semantics(
      header: true,
      child: Text(
        text.toUpperCase(),
        style: Theme.of(context).textTheme.labelSmall!.copyWith(
          color: PesaColors.of(context).textMuted,
          letterSpacing: 0.8,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
  );
}
