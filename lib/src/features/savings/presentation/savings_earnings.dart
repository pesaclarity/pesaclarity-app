import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/rate_text.dart';
import '../../../core/time/clock.dart';
import '../../../domain/savings/rate_history.dart';
import '../../../domain/savings/savings_account.dart';
import '../../../domain/savings/savings_estimate.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../../shared/widgets/amounts_hidden.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/sections.dart';
import '../../../theme/app_typography.dart';
import '../../../theme/pesa_colors.dart';
import '../application/account_rates_providers.dart';
import 'rate_fields.dart';

/// The words of Earnings and Rate history (Phase 3 mockup "M-Shwari").
abstract final class EarningsText {
  static const earnings = 'Earnings';
  static const confirmed = 'Confirmed';
  static const confirmedHint = 'Interest recorded';
  static const estimated = 'Estimated';
  static String estimatedHint(String since) =>
      "Since $since, at each day's rate";
  static const rateHistory = 'Rate history';
  static String from(String day) => 'From $day';
  static String between(String from, String to) => '$from to $to';
  static const interest = 'Interest';
  static const simpleAssumed = 'Simple, daily · not confirmed';
  static String kind(InterestKind kind, Compounding? every) => switch (kind) {
    InterestKind.simple => 'Simple, daily',
    InterestKind.compound => switch (every ?? Compounding.daily) {
      Compounding.daily => 'Compound, daily',
      Compounding.monthly => 'Compound, monthly',
      Compounding.quarterly => 'Compound, quarterly',
      Compounding.yearly => 'Compound, yearly',
    },
  };
  static const addRate = 'Add rate';
  static const addRateIntro =
      'The yearly rate before tax, and the day it started.';
  static const rate = 'Rate';
  static const startedOn = 'From';
  static const save = 'Save';
}

/// Earnings, confirmed and estimated, and the rate history with Add rate,
/// for a savings account (R-10, D-25). The estimate is never added to the
/// confirmed figures.
class SavingsEarnings extends ConsumerWidget {
  const SavingsEarnings({
    required this.account,
    required this.today,
    super.key,
  });

  final SavingsAccountSummary account;
  final CalendarDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rates = ref
        .watch(accountRateHistoryProvider)
        .value?[account.accountId];
    final estimate = savingsEstimate(account, rates, today);
    String plain(int minor) => shownMoney(
      context,
      minor,
      currency: account.currency,
      withCurrency: false,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (estimate != null && estimate.days > 0) ...[
          const SectionLabel(EarningsText.earnings),
          Card(
            key: const Key('savings-earnings'),
            child: Column(
              children: [
                _Row(
                  title: EarningsText.confirmed,
                  subtitle: EarningsText.confirmedHint,
                  value: plain(account.interestMinor),
                  strong: true,
                ),
                const Divider(height: 1),
                _Row(
                  key: const Key('savings-estimated'),
                  title: EarningsText.estimated,
                  subtitle: EarningsText.estimatedHint(
                    dayLabel(estimate.from, thisYear: today.year),
                  ),
                  value: plain(estimate.grossMinor),
                ),
              ],
            ),
          ),
        ],
        const SectionLabel(EarningsText.rateHistory),
        Card(
          key: const Key('savings-rate-history'),
          child: Column(
            children: [
              if (rates != null && !rates.isEmpty) ...[
                for (var i = rates.periods.length - 1; i >= 0; i--) ...[
                  _Row(
                    title: ratePercent(rates.periods[i].basisPoints),
                    subtitle: _when(rates, i),
                  ),
                  const Divider(height: 1),
                ],
                _Row(
                  title: EarningsText.interest,
                  trailing: switch (rates.periods.last) {
                    RatePeriod(:final kind?, :final compounding) =>
                      EarningsText.kind(kind, compounding),
                    _ => EarningsText.simpleAssumed,
                  },
                ),
                const Divider(height: 1),
              ],
              ListTile(
                key: const Key('savings-add-rate'),
                title: const Text(EarningsText.addRate),
                titleTextStyle: Theme.of(context).textTheme.bodyLarge!
                    .copyWith(fontWeight: FontWeight.w600),
                onTap: () => showAppSheet<void>(
                  context: context,
                  builder: (_) => AddRateSheet(accountId: account.accountId),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// `From 1 Dec 2026` for the rate in force now; `1 Jun to 30 Nov 2026`
  /// for an earlier one.
  static String _when(RateSchedule rates, int i) {
    final from = rates.periods[i].from;
    final last = rates.lastDayOf(i);
    if (last == null) return EarningsText.from(dateLabel(from));
    return EarningsText.between(
      from.year == last.year ? dayLabel(from) : dateLabel(from),
      dateLabel(last),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.strong = false,
    super.key,
  });

  final String title;
  final String? subtitle;

  /// An amount, already formatted and masked while amounts are hidden.
  final String? value;

  /// Words at the end, muted.
  final String? trailing;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = PesaColors.of(context).textMuted;
    final subtitle = this.subtitle;
    final value = this.value;
    final trailing = this.trailing;
    return MergeSemantics(
      child: ListTile(
        title: Text(title),
        subtitle: subtitle == null
            ? null
            : Text(subtitle, style: TextStyle(color: muted)),
        trailing: value != null
            ? FigureText(
                value,
                style: AppTypography.rowAmount(theme.colorScheme.onSurface)
                    .copyWith(fontWeight: strong ? FontWeight.w600 : null),
              )
            : trailing == null
            ? null
            : Text(
                trailing,
                style: theme.textTheme.bodyMedium!.copyWith(color: muted),
              ),
      ),
    );
  }
}

/// "Add rate": a yearly rate and the day it started, added to the
/// account's rate history (R-10).
class AddRateSheet extends ConsumerStatefulWidget {
  const AddRateSheet({required this.accountId, super.key});

  final int accountId;

  @override
  ConsumerState<AddRateSheet> createState() => _AddRateSheetState();
}

class _AddRateSheetState extends ConsumerState<AddRateSheet> {
  final _form = GlobalKey<FormState>();
  final _rate = TextEditingController();
  CalendarDate? _from;
  InterestKind _kind = InterestKind.simple;
  Compounding _compounding = Compounding.daily;
  bool _busy = false;

  @override
  void dispose() {
    _rate.dispose();
    super.dispose();
  }

  Future<void> _save(CalendarDate today) async {
    if (!_form.currentState!.validate()) return;
    final rate = rateFrom(_rate.text);
    if (rate == null || rate == 0) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    await ref
        .read(accountRateActionsProvider)
        .addRate(
          widget.accountId,
          rate,
          _from ?? today,
          kind: _kind,
          compounding: _compounding,
        );
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final today = CalendarDate.local(ref.watch(clockProvider)());
    return AmountsHiddenScope(
      child: Form(
        key: _form,
        child: SheetBody(
          title: EarningsText.addRate,
          subtitle: EarningsText.addRateIntro,
          children: [
            rateField(
              key: const Key('add-rate-percent'),
              controller: _rate,
              label: EarningsText.rate,
              onChanged: () {},
              required: true,
            ),
            const SizedBox(height: 16),
            DateField(
              key: const Key('add-rate-from'),
              label: EarningsText.startedOn,
              value: _from ?? today,
              onChanged: (day) => setState(() => _from = day),
              firstDate: CalendarDate(2000, 1, 1),
              lastDate: today,
            ),
            const SizedBox(height: 16),
            InterestKindFields(
              kind: _kind,
              compounding: _compounding,
              onKind: (k) => setState(() => _kind = k),
              onCompounding: (c) => setState(() => _compounding = c),
            ),
            const SizedBox(height: 24),
            FilledButton(
              key: const Key('add-rate-save'),
              onPressed: _busy ? null : () => _save(today),
              child: const Text(EarningsText.save),
            ),
          ],
        ),
      ),
    );
  }
}
