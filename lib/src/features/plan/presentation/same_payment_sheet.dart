import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/plan/month_plan.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/marks.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/pesa_colors.dart';
import '../../categoriser/presentation/category_suggestion_sheet.dart';
import '../../debts/presentation/debts_screen.dart' show monthLabel;
import '../application/plan_providers.dart';
import '../application/same_payment.dart';
import 'plan_screen.dart' show dayLabel;

/// What the "Same payment?" question says (audit SB-6).
abstract final class SamePaymentText {
  static const tag = 'Same payment?';
  static String sortRow(String bill) => '$bill: same payment?';
  static String sortDetail(String amount) =>
      'A payment of $amount was guessed as it';
  static String title(String bill) => 'Did this pay $bill?';
  static const why =
      'The app guessed it from the amount. A guess never marks a bill paid.';
  static String yes(String bill) => 'Yes, it paid $bill';
  static const no = "No, it's something else";
  static const notNow = 'Not now';
  static String guessed(String day, String bill) => '$day · guessed $bill';
  static String due(String day) => 'Due $day';
  static String effect(String bill) =>
      'Yes: $bill is paid and no longer set aside. No: choose what it was; '
      '$bill stays unpaid.';
}

/// "Same payment?" under [line] in [view]: shown while a payment guessed as
/// its category would pay what is still owed (SB-6), in an open month. Null
/// otherwise.
Widget? samePaymentTagFor(PlanView view, PlanLine line) {
  if (view.isClosed || line.categoryId == null) return null;
  final lines = [for (final c in view.review.categories) ...c.lines];
  final progress =
      lines.where((l) => identical(l.line, line)).firstOrNull ??
      lines
          .where(
            (l) =>
                l.line.source == line.source &&
                l.line.sourceId == line.sourceId &&
                l.line.dueDate == line.dueDate &&
                l.line.name == line.name,
          )
          .firstOrNull;
  if (progress == null || progress.isPaid || progress.guessedMinor <= 0) {
    return null;
  }
  return Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Builder(
        builder: (context) => PillButton(
          key: Key('guess-paid-${line.categoryId}-${line.name}'),
          label: SamePaymentText.tag,
          icon: Icons.help_outline,
          onPressed: () =>
              showSamePaymentSheet(context, month: view.plan.month, line: line),
        ),
      ),
    ),
  );
}

/// Asks whether the first payment guessed as [line]'s category paid it.
Future<void> showSamePaymentSheet(
  BuildContext context, {
  required YearMonth month,
  required PlanLine line,
}) => showAppSheet<void>(
  context: context,
  builder: (_) => SamePaymentSheet(month: month, line: line),
);

class SamePaymentSheet extends ConsumerWidget {
  const SamePaymentSheet({required this.month, required this.line, super.key});

  final YearMonth month;
  final PlanLine line;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guesses = ref
        .watch(guessedPaymentsProvider((month, line.categoryId!)))
        .value;
    final entry = guesses?.firstOrNull;
    final bill = line.billName ?? line.name;
    return SheetBody(
      title: SamePaymentText.title(bill),
      subtitle: SamePaymentText.why,
      children: [
        if (entry != null) ...[
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                _Side(
                  title: entry.payeeName ?? entry.counterpartyName ?? 'Payment',
                  detail: SamePaymentText.guessed(dayLabel(entry.date), bill),
                  amountMinor: entry.amountMinor,
                ),
                const Divider(height: 1),
                _Side(
                  title: bill,
                  detail: line.dueDate == null
                      ? monthLabel(month)
                      : SamePaymentText.due(dayLabel(line.dueDate!)),
                  amountMinor: line.amountMinor,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('guess-paid-yes'),
            onPressed: () => _yes(context, ref, entry),
            child: Text(SamePaymentText.yes(bill)),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('guess-paid-no'),
            onPressed: () => _no(context, entry),
            child: const Text(SamePaymentText.no),
          ),
        ],
        TextButton(
          key: const Key('guess-paid-not-now'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(SamePaymentText.notNow),
        ),
        Text(
          SamePaymentText.effect(bill),
          style: Theme.of(context).textTheme.bodySmall!
              .copyWith(color: PesaColors.of(context).textMuted),
        ),
      ],
    );
  }

  /// Confirms the guess, so the payment pays the bill; the usual "Use for
  /// all" note then offers the payee's other payments, with Undo.
  Future<void> _yes(
    BuildContext context,
    WidgetRef ref,
    LedgerEntry entry,
  ) async {
    await confirmCategory(context, entry, line.categoryId!, null);
    refreshPlan(ref);
    if (context.mounted) Navigator.of(context).pop();
  }

  /// The category picker, as anywhere else: the bill stays unpaid.
  Future<void> _no(BuildContext context, LedgerEntry entry) async {
    final navigator = Navigator.of(context);
    final host = navigator.context;
    navigator.pop();
    await showCategorySuggestionSheet(
      host,
      entry: entry,
      title: entry.payeeName ?? entry.counterpartyName ?? 'Payment',
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({
    required this.title,
    required this.detail,
    required this.amountMinor,
  });

  final String title;
  final String detail;
  final int amountMinor;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    subtitle: Text(detail),
    trailing: Text(
      shownMoney(context, amountMinor),
      style: AppTypography.rowAmount(Theme.of(context).colorScheme.onSurface),
    ),
  );
}

/// "Rent: same payment?" in Things to sort, one for each bill a guessed
/// payment may have paid this month (SB-6).
class SamePaymentCards extends ConsumerWidget {
  const SamePaymentCards({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(samePaymentLinesProvider);
    final month = ref.watch(currentMonthProvider);
    return Column(
      children: [
        for (final l in lines)
          Card(
            child: ListTile(
              key: Key('sort-guess-paid-${l.line.categoryId}-${l.line.name}'),
              title: Text(
                SamePaymentText.sortRow(l.line.billName ?? l.line.name),
              ),
              subtitle: Text(
                SamePaymentText.sortDetail(shownMoney(context, l.guessedMinor)),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  showSamePaymentSheet(context, month: month, line: l.line),
            ),
          ),
      ],
    );
  }
}
