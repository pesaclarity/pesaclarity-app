import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/debts/debt.dart';
import '../../../domain/debts/loan_reconciliation.dart';
import '../../../domain/ledger/balance_check.dart';
import '../../../domain/ledger/period_close.dart';
import '../../../domain/time/calendar.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/sections.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/ledger_controls_actions.dart';

/// "Still waiting" and "Ignore" for one gap, each kept with a reason as
/// its own item; the gap is never netted with another.
class GapChoices extends ConsumerWidget {
  const GapChoices(this.gap, {required this.currency, super.key});

  final BalanceGap gap;
  final String currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kept = ref.watch(gapExceptionProvider(gap)).value;
    final colors = PesaColors.of(context);
    Future<void> choose(ExceptionChoice choice) async {
      final reason = await askReason(
        context,
        title: choice == ExceptionChoice.ignored
            ? 'Why ignore this gap?'
            : 'What are you waiting for?',
      );
      if (reason == null) return;
      await keepGapChoice(ref, gap, currency, choice, reason);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (kept != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              key: const Key('gap-kept'),
              '${kept.ignored ? 'Ignored' : 'Still waiting'}: ${kept.reason}',
              style: TextStyle(color: colors.textMuted),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton(
              key: const Key('gap-still-waiting'),
              onPressed: () => choose(ExceptionChoice.stillWaiting),
              child: const Text('Still waiting'),
            ),
            OutlinedButton(
              key: const Key('gap-ignore'),
              onPressed: () => choose(ExceptionChoice.ignored),
              child: const Text('Ignore'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Asks for a required reason; null when the person cancels.
Future<String?> askReason(BuildContext context, {required String title}) {
  final text = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('reason-field'),
        controller: text,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Reason (required)'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('reason-save'),
          onPressed: () {
            if (text.text.trim().isEmpty) return;
            Navigator.pop(context, text.text.trim());
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

/// Loan check and period close on the balance check (mockup 03 A, C):
/// what replaced "Not available yet" with schema 81.
class LedgerControls extends ConsumerWidget {
  const LedgerControls({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loans = [
      for (final d in ref.watch(loansToCheckProvider).value ?? const <Debt>[])
        if (d.isFormal) d,
    ];
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final last = today.yearMonth.previous;
    final lastKey = ClosedPeriods.keyOf(last);
    final closed = ref.watch(closedPeriodsProvider).value;
    final colors = PesaColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (loans.isNotEmpty) ...[
          const SectionLabel('LOANS'),
          Card(
            key: const Key('balance-check-loans'),
            child: Column(
              children: [
                for (final d in loans)
                  ListTile(
                    key: Key('loan-check-${d.id}'),
                    title: Text(d.lender),
                    subtitle: Text(
                      'Book says ${shownMoney(context, d.balanceMinor, currency: d.currency)}'
                      ' · check against the lender',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showAppSheet<void>(
                      context: context,
                      builder: (_) => LoanCheckSheet(d),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SectionLabel('CLOSE A MONTH'),
        Card(
          key: const Key('balance-check-close'),
          child: Padding(
            padding: const EdgeInsets.all(Layout.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  closed?.periods.contains(lastKey) ?? false
                      ? '$lastKey is closed'
                      : 'Close $lastKey',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  'A closed month keeps its totals. A later change to it '
                  'posts as a dated correction in the open month, with a '
                  'reference to the original; the closed month is never '
                  'rewritten.',
                  style: TextStyle(color: colors.textMuted),
                ),
                if (closed != null && !closed.periods.contains(lastKey)) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    key: const Key('close-month'),
                    onPressed: () => closeMonth(ref, last),
                    child: Text('Close $lastKey'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Mockup 03 C: the lender's balance on a day against the book's, and
/// one dated interest adjustment with a required reason when the lender
/// says more is owed. Repayments are never touched.
class LoanCheckSheet extends ConsumerStatefulWidget {
  const LoanCheckSheet(this.debt, {super.key});

  final Debt debt;

  @override
  ConsumerState<LoanCheckSheet> createState() => _LoanCheckSheetState();
}

class _LoanCheckSheetState extends ConsumerState<LoanCheckSheet> {
  final _lender = TextEditingController();
  final _reason = TextEditingController();
  LoanReconciliation? _check;

  Future<void> _compare() async {
    final minor = parseMinor(_lender.text);
    if (minor == null) return;
    final today = CalendarDate.local(ref.read(clockProvider)());
    final check = await checkLoan(ref, widget.debt.id, minor, today);
    setState(() => _check = check);
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.debt;
    final check = _check;
    String money(int m) => shownMoney(context, m, currency: d.currency);
    return SheetBody(
      title: '${d.lender} check',
      children: [
        TextField(
          key: const Key('lender-balance'),
          controller: _lender,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
          decoration: InputDecoration(
            labelText: 'Lender says you owe today (${d.currency})',
          ),
          onChanged: (_) => _compare(),
        ),
        if (check != null) ...[
          const SizedBox(height: 12),
          LabelValueRow(
            label: 'Book says',
            value: money(check.appBalanceMinor),
          ),
          LabelValueRow(
            key: const Key('loan-gap'),
            label: 'Gap',
            value: money(check.gapMinor),
          ),
          const SizedBox(height: 8),
          switch (check.kind) {
            LoanGapKind.matched => const Tag(
              'Matches the lender',
              tone: Tone.success,
            ),
            LoanGapKind.lenderLower => const Text(
              key: Key('loan-lower'),
              'The lender says less is owed. That is never interest: a '
              'repayment is probably missing, or an interest part was '
              'recorded too high. Nothing is saved.',
            ),
            LoanGapKind.lenderHigher => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Past repayments stay as they are; one interest '
                  'adjustment is added, dated today.',
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('loan-reason'),
                  controller: _reason,
                  decoration: const InputDecoration(
                    labelText: 'Reason (required)',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('loan-save'),
                  onPressed: _reason.text.trim().isEmpty
                      ? null
                      : () async {
                          final navigator = Navigator.of(context);
                          await saveInterestAdjustment(
                            ref,
                            d.id,
                            check,
                            _reason.text,
                          );
                          navigator.pop();
                        },
                  child: const Text('Save adjustment'),
                ),
              ],
            ),
          },
        ],
      ],
    );
  }
}

/// Minor units from a typed amount with up to two decimals; null when it
/// is not one.
int? parseMinor(String text) {
  final clean = text.replaceAll(',', '').trim();
  final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(clean);
  if (m == null) return null;
  final cents = (m.group(2) ?? '').padRight(2, '0');
  return int.parse(m.group(1)!) * 100 + int.parse(cents);
}
