import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/forecast/cash_flow_forecast.dart' show ordinalDay;
import '../../../domain/income/payday.dart';
import '../../../domain/income/payday_rule.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_labels.dart';
import '../../../domain/time/week_start.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_settings.dart';
import '../../../theme/pesa_colors.dart';
import '../application/income_providers.dart';

/// The Settings row's line for the payday in force (mockup 27 A).
String paydaySummary(PaydayRule? rule, Payday? learnt) {
  if (rule != null) return rule.label;
  if (learnt == null) return 'From your messages';
  return 'From your messages · about every ${learnt.gapDays} days';
}

enum _Kind { messages, date, weekday, window, weeks }

_Kind _kindOf(PaydayRule? rule) => switch (rule) {
  null => _Kind.messages,
  MonthlyDate() => _Kind.date,
  MonthlyWeekday() => _Kind.weekday,
  PayWindow() => _Kind.window,
  EveryWeeks() => _Kind.weeks,
};

/// Settings › Payday (mockup 27 B): how the person is paid, or left to
/// their messages. Each change is saved at once; only where each pay cycle
/// starts and ends moves.
class PaydayRuleScreen extends ConsumerWidget {
  const PaydayRuleScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rule = ref.watch(paydayRuleProvider).value;
    final learnt = ref.watch(learntPaydayProvider).value;
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final kind = _kindOf(rule);
    void use(PaydayRule? r) => ref.read(paydayRuleProvider.notifier).use(r);

    PaydayRule starting(_Kind k) => switch (k) {
      _Kind.date => MonthlyDate(learnt?.last.day ?? 28),
      _Kind.weekday => const MonthlyWeekday(-1, DateTime.friday),
      _Kind.window => const PayWindow(29, 5),
      _ => EveryWeeks(2, from: learnt?.last ?? today),
    };

    final options = [
      (
        _Kind.messages,
        'From my messages',
        learnt == null
            ? 'No steady pay found yet'
            : 'Last paid ${dayLabel(learnt.last)} · about every '
                  '${learnt.gapDays} days',
      ),
      (_Kind.date, 'A date each month', 'Such as the 28th'),
      (_Kind.weekday, 'A weekday each month', 'Such as the last Friday'),
      (
        _Kind.window,
        'Any day between two dates',
        'Such as the 29th to the 5th',
      ),
      (_Kind.weeks, 'Every week or two', 'Such as every other Friday'),
    ];

    final next =
        rule?.upcoming(today) ?? [if (learnt != null) learnt.nextAfter(today)];

    final first = next.isEmpty ? null : next.first;
    final inDays = first == null ? 0 : today.daysUntil(first);

    return Scaffold(
      appBar: AppBar(title: const Text('Payday')),
      body: LedgerTileList(
        children: [
          if (first != null)
            LedgerHero(
              label: rule is PayWindow ? 'Next payday, by' : 'Next payday',
              text: dayLabel(first),
              caption: [
                weekdayFullName(first.weekday),
                switch (inDays) {
                      0 => 'today',
                      1 => 'in 1 day',
                      _ => 'in $inDays days',
                    } +
                    (rule is PayWindow && inDays > 0 ? ' at the latest' : ''),
              ].join(' · '),
            ),
          RadioGroup<_Kind>(
            groupValue: kind,
            onChanged: (k) {
              if (k == null || k == kind) return;
              use(k == _Kind.messages ? null : starting(k));
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: ledgerGroup(title: 'Paid', [
                for (final (k, title, detail) in options)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      RadioListTile<_Kind>(
                        key: Key('payday-${k.name}'),
                        value: k,
                        title: Text(title),
                        subtitle: k == kind && k != _Kind.messages
                            ? null
                            : Text(detail),
                      ),
                      if (k == kind && rule != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            ledgerGutter + 56,
                            0,
                            ledgerGutter,
                            16,
                          ),
                          child: _RuleFields(rule: rule, onChanged: use),
                        ),
                    ],
                  ),
              ]),
            ),
          ),
          if (next.isNotEmpty) ...[
            const LedgerSection('Next paydays'),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ledgerGutter,
                8,
                ledgerGutter,
                0,
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in next)
                    Chip(
                      label: Text(
                        '${weekdayNames[d.weekday - 1].substring(0, 3)} '
                        '${dayLabel(d)}',
                      ),
                    ),
                ],
              ),
            ),
          ],
          LedgerNote(
            [
              'Safe to spend and Since payday run to your next payday.',
              ?_weekendNote(rule, today),
            ].join(' '),
            key: const Key('payday-note'),
          ),
        ],
      ),
    );
  }
}

/// "28 Feb is a Sunday, so it is the Friday before." for the first
/// upcoming payday a weekend moves, within three.
String? _weekendNote(PaydayRule? rule, CalendarDate today) {
  if (rule is! MonthlyDate || rule.weekend == WeekendMove.stay) return null;
  final plain = MonthlyDate(rule.day, weekend: WeekendMove.stay);
  final planned = plain.upcoming(today.addDays(-3), count: 4);
  for (final d in planned) {
    if (!d.isWeekend || d.isBefore(today)) continue;
    final day = weekdayFullName(d.weekday);
    final moved = rule.weekend == WeekendMove.before
        ? 'the Friday before'
        : 'the Monday after';
    return '${dayLabel(d)} is a $day, so it is $moved.';
  }
  return null;
}

/// The settings of the chosen rule, as drop-downs.
class _RuleFields extends StatelessWidget {
  const _RuleFields({required this.rule, required this.onChanged});

  final PaydayRule rule;
  final ValueChanged<PaydayRule> onChanged;

  static final _days = [for (var d = 1; d <= 31; d++) (d, ordinalDay(d))];

  @override
  Widget build(BuildContext context) {
    final fields = switch (rule) {
      MonthlyDate(:final day, :final weekend) => [
        ChoiceMenu<int>(
          key: const Key('payday-day'),
          name: 'Day',
          expand: true,
          options: [..._days, (0, 'Last day')],
          value: day,
          onChanged: (d) => onChanged(MonthlyDate(d, weekend: weekend)),
        ),
        ChoiceMenu<WeekendMove>(
          key: const Key('payday-weekend'),
          name: 'On a weekend',
          expand: true,
          options: [
            for (final m in WeekendMove.values) (m, 'On a weekend: ${m.label}'),
          ],
          value: weekend,
          onChanged: (m) => onChanged(MonthlyDate(day, weekend: m)),
        ),
      ],
      MonthlyWeekday(:final nth, :final weekday) => [
        ChoiceMenu<int>(
          key: const Key('payday-nth'),
          name: 'Which',
          expand: true,
          options: [
            for (final n in [1, 2, 3, 4, -1]) (n, nthLabel(n)),
          ],
          value: nth,
          onChanged: (n) => onChanged(MonthlyWeekday(n, weekday)),
        ),
        ChoiceMenu<int>(
          key: const Key('payday-weekday'),
          name: 'Weekday',
          expand: true,
          options: [
            for (var w = DateTime.monday; w <= DateTime.sunday; w++)
              (w, weekdayFullName(w)),
          ],
          value: weekday,
          onChanged: (w) => onChanged(MonthlyWeekday(nth, w)),
        ),
      ],
      PayWindow(:final from, :final to) => [
        Row(
          children: [
            Expanded(
              child: ChoiceMenu<int>(
                key: const Key('payday-from'),
                name: 'From',
                expand: true,
                options: _days,
                value: from,
                onChanged: (d) {
                  if (d != to) onChanged(PayWindow(d, to));
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ChoiceMenu<int>(
                key: const Key('payday-to'),
                name: 'To',
                expand: true,
                options: _days,
                value: to,
                onChanged: (d) {
                  if (d != from) onChanged(PayWindow(from, d));
                },
              ),
            ),
          ],
        ),
        Text(
          'Until it comes, plans run to the ${ordinalDay(to)}, so the money '
          'lasts. When your salary lands, a new pay cycle starts that day.',
          style: Theme.of(context).textTheme.bodySmall!
              .copyWith(color: PesaColors.of(context).textMuted),
        ),
      ],
      EveryWeeks(:final every, :final from) => [
        ChoiceMenu<int>(
          key: const Key('payday-every'),
          name: 'How often',
          expand: true,
          options: const [(1, 'Every week'), (2, 'Every two weeks')],
          value: every,
          onChanged: (n) => onChanged(EveryWeeks(n, from: from)),
        ),
        OutlinedButton(
          key: const Key('payday-from-date'),
          onPressed: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: DateTime(from.year, from.month, from.day),
              firstDate: DateTime(from.year - 1),
              lastDate: DateTime(from.year + 1, 12, 31),
              helpText: 'A payday',
            );
            if (picked == null) return;
            onChanged(
              EveryWeeks(
                every,
                from: CalendarDate(picked.year, picked.month, picked.day),
              ),
            );
          },
          child: Text(
            'A payday: ${weekdayFullName(from.weekday)} ${dayLabel(from)}',
          ),
        ),
      ],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, f) in fields.indexed) ...[
          if (i > 0) const SizedBox(height: 8),
          f,
        ],
      ],
    );
  }
}
