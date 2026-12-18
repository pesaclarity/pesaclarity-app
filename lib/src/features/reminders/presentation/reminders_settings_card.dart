import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/reminders/daily_amount_reminders.dart';
import '../../../domain/reminders/reminder_settings.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/widgets/choice_menu.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../application/reminders_controller.dart';
import 'budget_share.dart';

/// The Reminders section of Profile: what to be reminded about, how early,
/// and when the daily safe-to-spend notification shows.
class RemindersSettingsCard extends ConsumerWidget {
  const RemindersSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(remindersControllerProvider).value;
    final controller = ref.read(remindersControllerProvider.notifier);

    void set(ReminderSettings Function(ReminderSettings) update) =>
        controller.change(update);

    final on = settings != null && settings.enabled;
    final daily = on ? _DailyAmount(context, settings.dailyAmount, set) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile.adaptive(
          secondary: const RowIcon(Icons.notifications_outlined),
          title: const Text('Reminders'),
          subtitle: const Text(
            'Notifications from this phone before money is due',
          ),
          value: settings?.enabled ?? false,
          onChanged: settings == null
              ? null
              : (on) => _setEnabled(context, ref, on),
        ),
        if (on && daily != null)
          ...ledgerGroup(title: 'Your daily amount', [
            SwitchListTile.adaptive(
              title: const Text('Daily safe-to-spend'),
              subtitle: const Text('What you can spend today'),
              value: settings.dailySafeToSpend,
              onChanged: (on) => set((s) => s.copyWith(dailySafeToSpend: on)),
            ),
            if (settings.dailySafeToSpend)
              ListTile(
                title: const Text('Daily at'),
                trailing: Text(
                  _timeOf(settings.dailyMinuteOfDay).format(context),
                ),
                onTap: () => _pickTime(context, ref, settings.dailyMinuteOfDay),
              ),
            ...daily.amountRows,
          ]),
        if (settings != null) _BudgetAlertsSection(settings, set),
        if (on && daily != null) ...[
          ...ledgerGroup(title: 'Money coming and going', [
            SwitchListTile.adaptive(
              title: const Text('Bills'),
              subtitle: const Text('Unpaid bills in your plan'),
              value: settings.bills,
              onChanged: (on) => set((s) => s.copyWith(bills: on)),
            ),
            SwitchListTile.adaptive(
              title: const Text('Payday'),
              subtitle: const Text('A nudge to split your pay'),
              value: settings.payday,
              onChanged: (on) => set((s) => s.copyWith(payday: on)),
            ),
            SwitchListTile.adaptive(
              title: const Text('Card charges'),
              subtitle: const Text('Charges that repeat every month'),
              value: settings.cardCharges,
              onChanged: (on) => set((s) => s.copyWith(cardCharges: on)),
            ),
            ChoiceTile<int>(
              title: const Text('Remind me'),
              trailing: ChoiceMenu<int>(
                key: const Key('reminders-lead-days'),
                name: 'Remind me',
                options: [
                  for (final option in ReminderSettings.leadDayChoices)
                    (option, leadDaysLabel(option)),
                ],
                value: settings.leadDays,
                itemKey: (days) => Key('lead-days-$days'),
                onChanged: (days) => set((s) => s.copyWith(leadDays: days)),
              ),
            ),
            daily.milestones,
          ]),
          ...ledgerGroup(title: 'Quiet and private', daily.quietRows),
          const LedgerNote.atTiles(
            'All made on this phone; nothing comes from a server. Do not '
            'disturb is respected.',
          ),
        ],
      ],
    );
  }

  Future<void> _setEnabled(BuildContext context, WidgetRef ref, bool on) async {
    final done = await ref
        .read(remindersControllerProvider.notifier)
        .setEnabled(on);
    if (!done && context.mounted) {
      showNote(
        context,
        'Allow notifications for Pesa Clarity in phone settings to get '
        'reminders.',
      );
    }
  }

  Future<void> _pickTime(
    BuildContext context,
    WidgetRef ref,
    int current,
  ) async {
    final picked = await pickTime(
      context,
      initialTime: _timeOf(current),
      helpText: 'Daily safe-to-spend at',
    );
    if (picked != null) {
      await ref
          .read(remindersControllerProvider.notifier)
          .change(
            (s) =>
                s.copyWith(dailyMinuteOfDay: picked.hour * 60 + picked.minute),
          );
    }
  }

  static TimeOfDay _timeOf(int minuteOfDay) =>
      TimeOfDay(hour: minuteOfDay ~/ 60, minute: minuteOfDay % 60);
}

/// Your daily amount: the morning amount, the evening reminder when it
/// helps, milestones, quiet hours and amounts on the lock screen. Each is
/// off until turned on. Its rows sit in three of the card's groups.
class _DailyAmount {
  _DailyAmount(this.context, this.daily, this.set);

  final BuildContext context;
  final DailyAmountReminders daily;
  final void Function(ReminderSettings Function(ReminderSettings)) set;

  void _change(DailyAmountReminders Function(DailyAmountReminders) update) =>
      set((s) => s.copyWith(dailyAmount: update(s.dailyAmount)));

  String _time(int minute) =>
      RemindersSettingsCard._timeOf(minute).format(context);

  Future<void> _pick(
    String help,
    int current,
    DailyAmountReminders Function(DailyAmountReminders, int) update,
  ) async {
    final picked = await pickTime(
      context,
      initialTime: RemindersSettingsCard._timeOf(current),
      helpText: help,
    );
    if (picked != null) {
      _change((d) => update(d, picked.hour * 60 + picked.minute));
    }
  }

  /// A time under the switch it belongs to, set in from the rows.
  Widget _at(String key, String help, int minute, void Function() onTap) {
    final start = ledgerTileStart(context);
    return ListTile(
      key: Key(key),
      contentPadding: EdgeInsetsDirectional.only(start: start + 16, end: start),
      title: const Text('At'),
      trailing: Text(
        _time(minute),
        style: Theme.of(context).textTheme.titleSmall,
      ),
      onTap: onTap,
    );
  }

  /// A switch with its time under it, one line between hairlines.
  Widget _withTime(Widget toggle, Widget? at) => at == null
      ? toggle
      : Column(mainAxisSize: MainAxisSize.min, children: [toggle, at]);

  List<Widget> get amountRows => [
    _withTime(
      SwitchListTile.adaptive(
        key: const Key('daily-morning'),
        title: const Text('Morning'),
        subtitle: const Text("Today's amount"),
        value: daily.morning,
        onChanged: (on) => _change((d) => d.copyWith(morning: on)),
      ),
      daily.morning
          ? _at(
              'daily-morning-at',
              'Morning at',
              daily.morningMinute,
              () => _pick(
                'Morning at',
                daily.morningMinute,
                (d, m) => d.copyWith(morningMinute: m),
              ),
            )
          : null,
    ),
    _withTime(
      SwitchListTile.adaptive(
        key: const Key('daily-evening'),
        title: const Text('Evening, when it helps'),
        subtitle: const Text('Only on days near or over the amount'),
        value: daily.evening,
        onChanged: (on) => _change((d) => d.copyWith(evening: on)),
      ),
      daily.evening || daily.everyEvening
          ? _at(
              'daily-evening-at',
              'Evening at',
              daily.eveningMinute,
              () => _pick(
                'Evening at',
                daily.eveningMinute,
                (d, m) => d.copyWith(eveningMinute: m),
              ),
            )
          : null,
    ),
    SwitchListTile.adaptive(
      key: const Key('daily-every-evening'),
      title: const Text('Every evening'),
      subtitle: const Text('Also on days that are fine'),
      value: daily.everyEvening,
      onChanged: (on) => _change((d) => d.copyWith(everyEvening: on)),
    ),
  ];

  Widget get milestones => SwitchListTile.adaptive(
    key: const Key('daily-milestones'),
    title: const Text('Milestones'),
    subtitle: const Text('7, 14, 30 and 100 days in a row'),
    value: daily.milestones,
    onChanged: (on) => _change((d) => d.copyWith(milestones: on)),
  );

  List<Widget> get quietRows => [
    ListTile(
      key: const Key('daily-quiet'),
      title: const Text('Quiet hours'),
      trailing: Text(
        '${_time(daily.quietFrom)} – ${_time(daily.quietTo)}',
        style: Theme.of(context).textTheme.titleSmall,
      ),
      onTap: () async {
        await _pick(
          'Quiet from',
          daily.quietFrom,
          (d, m) => d.copyWith(quietFrom: m),
        );
        if (!context.mounted) return;
        await _pick(
          'Quiet until',
          daily.quietTo,
          (d, m) => d.copyWith(quietTo: m),
        );
      },
    ),
    SwitchListTile.adaptive(
      key: const Key('daily-amounts-lock-screen'),
      title: const Text('Amounts on lock screen'),
      subtitle: const Text('Off: "$privateDailyAmountText"'),
      value: daily.amountsOnLockScreen,
      onChanged: (on) => _change((d) => d.copyWith(amountsOnLockScreen: on)),
    ),
  ];
}

/// Budget alerts: when a Plan category nears its plan. The card in Plan and
/// on Home follows this switch; notifications also need Reminders on.
class _BudgetAlertsSection extends StatelessWidget {
  const _BudgetAlertsSection(this.settings, this.set);

  final ReminderSettings settings;
  final void Function(ReminderSettings Function(ReminderSettings)) set;

  @override
  Widget build(BuildContext context) {
    final percent = settings.budgetAlertPercent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...ledgerGroup(title: 'Budget alerts', [
          SwitchListTile.adaptive(
            key: const Key('budget-alerts'),
            title: const Text('Budget alerts'),
            subtitle: const Text('When a Plan category nears its plan'),
            value: settings.budgetAlerts,
            onChanged: (on) => set((s) => s.copyWith(budgetAlerts: on)),
          ),
          if (settings.budgetAlerts) ...[
            ChoiceTile<int>(
              title: const Text('Warn me at'),
              trailing: shareMenu(
                context,
                key: const Key('budget-alert-share'),
                options: shareChoices(percent),
                value: percent,
                shownAs: (p) => '$p%',
                onChanged: (p) => set((s) => s.copyWith(budgetAlertPercent: p)),
              ),
            ),
            SwitchListTile.adaptive(
              title: const Text('Again when over'),
              subtitle: const Text('One more alert when it passes 100%'),
              value: settings.budgetAlertAgainWhenOver,
              onChanged: (on) =>
                  set((s) => s.copyWith(budgetAlertAgainWhenOver: on)),
            ),
            SwitchListTile.adaptive(
              key: const Key('budget-alert-amounts'),
              title: const Text('Amounts on lock screen'),
              subtitle: const Text(
                'Off: names the category and the share only',
              ),
              value: settings.budgetAlertAmountsOnLockScreen,
              onChanged: (on) =>
                  set((s) => s.copyWith(budgetAlertAmountsOnLockScreen: on)),
            ),
          ],
        ]),
        if (settings.budgetAlerts)
          const LedgerNote.atTiles(
            'A category can have its own share: tap it in Plan.',
          ),
      ],
    );
  }
}
