import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/debts/debt.dart';
import '../../../domain/debts/next_due.dart';
import '../../../domain/enums.dart' show TransactionSource;
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../../shared/format/date_labels.dart' show relativeDays, weekdayName;
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../../accounts/application/institution_catalogue.dart';
import '../../savings/presentation/savings_prompt_card.dart' show AskCard;
import '../application/debt_actions.dart';
import '../application/debts_overview_provider.dart';
import '../application/hand_repayment_suggestions.dart';
import 'debt_payment_sheet.dart';
import 'debt_sheet.dart';
import 'debts_screen.dart' show debtRateLabel;
import 'due_line.dart';
import 'interest_split.dart';
import 'payment_interest_sheet.dart';

/// Opens the details of the loan [debtId].
Future<void> showLoanDetail(BuildContext context, int debtId) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => LoanDetailScreen(debtId: debtId)),
    );

/// One loan laid out plainly: what is left, the next instalment and when it
/// is due, the last payment, and where the due date came from.
///
/// Message text is never kept (only a hash of it), so the screen names the
/// message's sender and day rather than quoting it.
class LoanDetailScreen extends ConsumerWidget {
  const LoanDetailScreen({required this.debtId, super.key});

  final int debtId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(debtsOverviewProvider);
    final overview = state.value;
    final debt = overview?.debts.where((d) => d.id == debtId).firstOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text(debt?.lender ?? 'Loan'),
        actions: [
          if (overview != null && debt != null) ...[
            PillButton(
              label: 'Edit',
              tooltip: 'Edit this loan',
              onPressed: () =>
                  showDebtSheet(context, today: overview.today, debt: debt),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
      body: overview == null
          ? state.hasError
                ? ErrorView(
                    'This loan could not load.',
                    onRetry: () => ref.invalidate(debtsOverviewProvider),
                  )
                : const LoadingView()
          : debt == null
          ? const _Gone()
          : ListView(
              padding: EdgeInsets.fromLTRB(
                Layout.gutter,
                8,
                Layout.gutter,
                Layout.listEnd(context),
              ),
              children: [
                _BalanceCard(
                  debt: debt,
                  paidFraction: overview.paidFraction(debt),
                  cleared: overview.plan.debt(debt.id).paidOffIn,
                ),
                _BalanceGapCard(debt: debt),
                _SameRepaymentCards(debtId: debt.id, today: overview.today),
                if (debt.balanceMinor > 0) ...[
                  const SizedBox(height: Layout.cardGap),
                  FilledButton(
                    key: const Key('loan-record-repayment'),
                    onPressed: () => showDebtPaymentSheet(
                      context,
                      debt: debt,
                      today: overview.today,
                    ),
                    child: const Text('Record repayment'),
                  ),
                ],
                const SizedBox(height: Layout.cardGap),
                _ScheduleCard(debt: debt, today: overview.today),
                // The latest is Last payment above; these are the rest.
                if (debt.payments.length > 1)
                  _Repayments(debt: debt, today: overview.today),
              ],
            ),
    );
  }
}

/// Asks about a gap between the lender's stated balance and the person's
/// records where the lender says less is owed (owner decision, 24 Dec
/// 2026): Yes brings the records to the lender's figure; No keeps both.
class _BalanceGapCard extends ConsumerWidget {
  const _BalanceGapCard({required this.debt});

  final Debt debt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = debt.recordsBalanceMinor;
    if (debt.gapItemId == null ||
        debt.unexplainedMinor >= 0 ||
        records == null) {
      return const SizedBox.shrink();
    }
    Future<void> answer(bool yes) async {
      final container = ProviderScope.containerOf(context, listen: false);
      try {
        await container
            .read(debtActionsProvider)
            .answerGap(
              debt.id,
              repaidOutside: yes,
              at: container.read(clockProvider)(),
            );
      } on StateError {
        // Answered already (a second tap): nothing more to do.
      }
      refreshDebts(container);
    }

    return Padding(
      padding: const EdgeInsets.only(top: Layout.cardGap),
      child: AskCard(
        key: Key('loan-gap-${debt.id}'),
        attached: false,
        icon: null,
        title: 'Repaid outside messages?',
        // The lender's figure is the balance above it.
        body:
            'Your records: ${shownMoney(context, math.max(records, 0), withCurrency: true)}',
        primary: OutlinedButton(
          key: const Key('loan-gap-yes'),
          onPressed: () => answer(true),
          child: const Text('Yes'),
        ),
        secondary: TextButton(
          key: const Key('loan-gap-no'),
          onPressed: () => answer(false),
          child: const Text('No'),
        ),
      ),
    );
  }
}

/// One card per repayment typed by hand that may be the same payment as a
/// message or statement line on this loan (DB-1, DB-2): Link counts it
/// once; Not the same keeps both and stops asking about the pair.
class _SameRepaymentCards extends ConsumerWidget {
  const _SameRepaymentCards({required this.debtId, required this.today});

  final int debtId;
  final CalendarDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asks = ref.watch(handRepaymentAsksProvider(debtId)).value;
    if (asks == null || asks.isEmpty) return const SizedBox.shrink();
    final actions = ref.read(handRepaymentAskActionsProvider);
    String day(CalendarDate d) => dayLabel(d, thisYear: today.year);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final ask in asks) ...[
          const SizedBox(height: Layout.cardGap),
          AskCard(
            key: Key('same-repayment-${ask.paymentId}-${ask.transactionId}'),
            attached: false,
            icon: null,
            title: 'Same repayment?',
            body: [
              '${shownMoney(context, ask.amountMinor, withCurrency: true)} '
                  'typed on ${day(ask.typedOn)}',
              '${ask.accountName}${switch (ask.source) {
                TransactionSource.sms => ' message',
                TransactionSource.statement => ' statement',
                TransactionSource.manual => '',
              }} ${day(ask.carriedOn)}',
            ].join(' · '),
            primary: OutlinedButton(
              key: Key('same-repayment-link-${ask.paymentId}'),
              onPressed: () => actions.link(ask),
              child: const Text('Link'),
            ),
            secondary: TextButton(
              key: Key('same-repayment-not-${ask.paymentId}'),
              onPressed: () => actions.notSame(ask),
              child: const Text('Not the same'),
            ),
          ),
        ],
      ],
    );
  }
}

/// The loan is paid off or was deleted.
class _Gone extends StatelessWidget {
  const _Gone();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(Layout.gutter),
    child: Text(
      'Nothing is owed on this loan now.',
      style: Theme.of(context).textTheme.bodyLarge,
    ),
  );
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({
    required this.debt,
    required this.paidFraction,
    required this.cleared,
  });

  final Debt debt;
  final double paidFraction;
  final YearMonth? cleared;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final paid = (paidFraction * 100).floor();
    final details = [
      '$paid% paid',
      if (debt.chargesInterest)
        '${debtRateLabel(debt.annualRateBasisPoints)} p.a.',
      if (cleared case final month?) 'cleared ${monthLabel(month)}',
    ].join(' · ');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Layout.cardPadding),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Outstanding balance',
              style: theme.textTheme.bodyMedium!.copyWith(
                color: colors.textMuted,
              ),
            ),
            const SizedBox(height: 4),
            FigureText(
              shownMoney(context, debt.balanceMinor, withCurrency: true),
              style: AppTypography.headlineFigure(theme.colorScheme.onSurface),
            ),
            if (debt.overpaidMinor > 0) ...[
              const SizedBox(height: 4),
              Text(
                'Overpaid ${shownMoney(context, debt.overpaidMinor, withCurrency: true)}',
                key: const Key('loan-overpaid'),
                style: theme.textTheme.bodyMedium!.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            // The balance is the lender's figure (owner decision, 24 Dec
            // 2026). Once the person said the gap was not repaid outside
            // messages, what their records add up to shows beside it.
            if (debt.gapDisputed ? debt.recordsBalanceMinor : null
                case final records?
                when math.max(records, 0) != debt.balanceMinor) ...[
              const SizedBox(height: 4),
              Text(
                'Your records: ${shownMoney(context, math.max(records, 0), withCurrency: true)}',
                key: const Key('loan-your-records'),
                style: theme.textTheme.bodyMedium!.copyWith(
                  color: colors.textMuted,
                ),
              ),
            ],
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: paidFraction,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              color: colors.link,
              backgroundColor: colors.border,
              semanticsLabel: '$paid% paid',
            ),
            const SizedBox(height: 8),
            Text(
              details,
              style: theme.textTheme.bodySmall!.copyWith(
                color: colors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScheduleCard extends ConsumerWidget {
  const _ScheduleCard({required this.debt, required this.today});

  final Debt debt;
  final CalendarDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final due = debt.nextDue;
    final last = debt.lastPayment;
    final rows = <Widget>[
      if (debt.minimumPaymentMinor > 0)
        _Fact(
          label: 'Next payment',
          value: shownMoney(
            context,
            debt.minimumPaymentMinor,
            withCurrency: true,
          ),
          amount: true,
        ),
      if (due != null) _dueRow(context, due),
      if (last != null)
        _Fact(
          label: 'Last payment',
          value: shownMoney(context, last.amountMinor, withCurrency: true),
          amount: true,
          note:
              '${_weekday(last.date)}, '
              '${dayLabel(last.date, thisYear: today.year)}',
        ),
      if (last != null && debt.lastPaymentRef != null && debt.isFormal)
        _InterestLine(
          debt: debt,
          payment: last,
          paymentRef: debt.lastPaymentRef!,
          thisYear: today.year,
        ),
      if (due != null) _SourceLine(due.source, today: today),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const Divider(height: 1),
            rows[i],
          ],
        ],
      ),
    );
  }

  Widget _dueRow(BuildContext context, NextDue due) {
    final state = due.statusOn(today).state;
    final (_, color) = dueLook(context, state);
    return _Fact(
      label: 'Due',
      value: '${_weekday(due.date)}, ${dateLabel(due.date)}',
      note: state == DueState.paid
          ? 'paid since'
          : relativeDays(due.date, today: today),
      noteColor: color,
    );
  }
}

/// The repayments before the last one, newest first: the latest few, and
/// the rest on asking.
class _Repayments extends StatefulWidget {
  const _Repayments({required this.debt, required this.today});

  final Debt debt;
  final CalendarDate today;

  @override
  State<_Repayments> createState() => _RepaymentsState();
}

class _RepaymentsState extends State<_Repayments> {
  static const _first = 6;
  var _all = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final payments = widget.debt.payments.skip(1).toList();
    final shown = _all ? payments : payments.take(_first).toList();
    return Column(
      key: const Key('loan-repayments'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
          child: Text(
            'Earlier repayments · ${payments.length}',
            style: theme.textTheme.titleSmall,
          ),
        ),
        Card(
          child: Column(
            children: [
              for (final (i, p) in shown.indexed) ...[
                if (i > 0) const Divider(height: 1),
                _Fact(
                  label:
                      '${_weekday(p.date)}, '
                      '${dayLabel(p.date, thisYear: widget.today.year)}',
                  value: shownMoney(
                    context,
                    p.amountMinor,
                    currency: widget.debt.currency,
                    withCurrency: false,
                  ),
                  amount: true,
                ),
              ],
            ],
          ),
        ),
        if (!_all && payments.length > _first)
          TextButton(
            key: const Key('loan-repayments-all'),
            onPressed: () => setState(() => _all = true),
            child: Text('Show all ${payments.length}'),
          ),
      ],
    );
  }
}

/// How much of the last payment was interest, with the way to say so:
/// "Interest not given · Add interest" until someone does: the whole
/// payment lowers what is owed, as no interest is made up (HX-35).
class _InterestLine extends StatelessWidget {
  const _InterestLine({
    required this.debt,
    required this.payment,
    required this.paymentRef,
    required this.thisYear,
  });

  final Debt debt;
  final DebtPayment payment;
  final RepaymentRef paymentRef;
  final int thisYear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall!.copyWith(
      color: PesaColors.of(context).textMuted,
    );
    final interest = paymentRef.interestMinor;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        Layout.cardPadding,
        4,
        8,
        4,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              interest == null
                  ? InterestText.allPrincipal
                  : InterestText.interestOf(
                      shownMoney(context, interest, withCurrency: true),
                    ),
              style: style,
            ),
          ),
          TextButton(
            key: const Key('loan-add-interest'),
            onPressed: () => showPaymentInterestSheet(
              context,
              debt: debt,
              payment: payment,
              ref: paymentRef,
              thisYear: thisYear,
            ),
            child: Text(
              interest == null
                  ? InterestText.addInterest
                  : InterestText.editInterest,
            ),
          ),
        ],
      ),
    );
  }
}

String _weekday(CalendarDate date) => weekdayName(date).substring(0, 3);

/// A line of the loan's schedule: [label] at the start, [value] at the end
/// and [note] under the value. As in [LabelValueRow], the value stays beside
/// the label while both fit with no word of the label broken, and otherwise
/// takes its own line under it, so an amount is never split.
class _Fact extends StatelessWidget {
  const _Fact({
    required this.label,
    required this.value,
    this.amount = false,
    this.note,
    this.noteColor,
  });

  final String label;

  /// Already formatted, and masked while amounts are hidden.
  final String value;

  /// Whether [value] is an amount, drawn whole as [FigureText] draws one.
  final bool amount;
  final String? note;

  /// The note's colour when it means something, such as amber when the day
  /// is close; muted otherwise.
  final Color? noteColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final labelStyle = theme.textTheme.bodyMedium!.copyWith(
      color: colors.textMuted,
    );
    final valueStyle = theme.textTheme.bodyLarge!.copyWith(
      color: theme.colorScheme.onSurface,
      fontWeight: FontWeight.w600,
    );
    final noteStyle = theme.textTheme.bodySmall!.copyWith(
      color: noteColor ?? colors.textMuted,
      fontWeight: noteColor == null ? null : FontWeight.w600,
    );
    final note = this.note;
    final end = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (amount)
          FigureText(value, style: valueStyle)
        else
          Text(value, style: valueStyle, textAlign: TextAlign.end),
        if (note != null) ...[
          const SizedBox(height: 2),
          Text(note, style: noteStyle, textAlign: TextAlign.end),
        ],
      ],
    );
    final needs =
        _widestWord(context, label, labelStyle) +
        Layout.cardGap +
        math.max(
          amount
              ? FigureText.numberWidth(context, value, valueStyle)
              : textLineWidth(context, value, valueStyle),
          note == null ? 0.0 : textLineWidth(context, note, noteStyle),
        );
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Layout.cardPadding,
          vertical: 14,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) => needs <= constraints.maxWidth
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(label, style: labelStyle)),
                    const SizedBox(width: Layout.cardGap),
                    end,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(label, style: labelStyle),
                    const SizedBox(height: 4),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: end,
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// The widest word of [text] in [style] at the phone's text size: the
/// narrowest it can wrap to.
double _widestWord(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
  )..layout();
  final width = painter.minIntrinsicWidth;
  painter.dispose();
  return width;
}

/// Where the due date came from: `From your KCB messages · 20 Nov`, or the
/// person's own edit.
class _SourceLine extends ConsumerWidget {
  const _SourceLine(this.source, {required this.today});

  final DueSource? source;
  final CalendarDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final style = theme.textTheme.bodySmall!.copyWith(color: colors.textMuted);
    final from = source;
    final InlineSpan text;
    final IconData icon;
    if (from == null) {
      icon = Icons.edit_outlined;
      text = const TextSpan(text: 'Due date set by you');
    } else {
      icon = Icons.chat_bubble_outline;
      final institution = ref
          .watch(institutionCatalogueProvider)
          .where((i) => i.id == from.institutionId)
          .firstOrNull;
      final name = institution?.name ?? from.account;
      final day = dayLabel(
        CalendarDate.local(from.readAt),
        thisYear: today.year,
      );
      text = TextSpan(
        children: [
          if (name == null)
            const TextSpan(text: 'From your messages')
          else ...[
            const TextSpan(text: 'From your '),
            TextSpan(
              text: name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const TextSpan(text: ' messages'),
          ],
          TextSpan(text: ' · $day'),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Layout.cardPadding,
        vertical: 12,
      ),
      child: IconLine(
        icon: icon,
        text: text,
        style: style,
        iconSize: 16,
        gap: 8,
      ),
    );
  }
}
