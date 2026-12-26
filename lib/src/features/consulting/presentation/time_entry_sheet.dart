import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../domain/hours/hours.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_formats.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/colour_row.dart';
import '../../../shared/widgets/marks.dart';
import '../../../theme/layout.dart';
import '../application/client_providers.dart';
import '../application/timesheet_providers.dart';
import 'ledger_parts.dart' show clientColour, clientColourKey;

/// Opens a new time entry for [day] (mockup 11).
Future<void> showTimeEntrySheet(
  BuildContext context, {
  required CalendarDate day,
  int? clientId,
}) => showAppSheet<void>(
  context: context,
  builder: (_) => TimeEntrySheet(day: day, clientId: clientId),
);

/// A new entry: client, task, date and duration. The rate comes from the
/// client's dated rate set and is shown read-only, with what this entry
/// bills; or the timer starts instead.
class TimeEntrySheet extends ConsumerStatefulWidget {
  const TimeEntrySheet({required this.day, this.clientId, super.key});

  final CalendarDate day;
  final int? clientId;

  @override
  ConsumerState<TimeEntrySheet> createState() => _TimeEntrySheetState();
}

class _TimeEntrySheetState extends ConsumerState<TimeEntrySheet> {
  late int? _client = widget.clientId;
  int? _engagement;
  int? _project;
  final _task = TextEditingController();
  final _hours = TextEditingController();
  bool _billable = true;
  bool _busy = false;

  /// The entry's colour on the Work calendar, a palette key; null for the
  /// client's.
  String? _colour;

  @override
  void dispose() {
    _task.dispose();
    _hours.dispose();
    super.dispose();
  }

  int? get _minutes => minutesFrom(_hours.text);

  Future<void> _run(Future<void> Function(Timesheet t) action) async {
    setState(() => _busy = true);
    await action(ref.read(timesheetActionsProvider));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clients = ref.watch(consultingClientsProvider).value ?? const [];
    final client = _client ?? clients.firstOrNull?.id;
    final project = _project;
    // A project with its own rate is priced at it (as the entry is saved).
    final rate = project != null
        ? ref
              .watch(projectRateProvider((project: project, day: widget.day)))
              .value
        : client == null
        ? null
        : ref.watch(dayRateProvider((client: client, day: widget.day))).value;
    final engagements =
        (client == null
            ? null
            : ref.watch(clientEngagementsProvider(client)).value) ??
        const [];
    final projects =
        (_engagement == null
            ? null
            : ref.watch(engagementProjectsProvider(_engagement!)).value) ??
        const [];
    final minutes = _minutes;
    final hasTask = _task.text.trim().isNotEmpty;
    final canSave = client != null && hasTask && minutes != null && !_busy;
    return SheetBody(
      title: 'New entry',
      subtitle: '${weekdayName(widget.day)} ${shortDate(widget.day)}',
      children: [
        ClientPicker(
          key: const Key('entry-client'),
          clients: clients,
          value: client,
          onChanged: (v) => setState(() {
            _client = v;
            _engagement = null;
            // Another client: its own colour is Default.
            if (v != null && _colour == clientColourKey(v)) _colour = null;
          }),
        ),
        if (engagements.isNotEmpty) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int?>(
            key: const Key('entry-engagement'),
            initialValue: _engagement,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Engagement / project',
            ),
            items: [
              const DropdownMenuItem(child: Text('None')),
              for (final e in engagements)
                DropdownMenuItem(value: e.id, child: Text(e.name)),
            ],
            onChanged: (v) => setState(() {
              _engagement = v;
              _project = null;
            }),
          ),
        ],
        if (projects.isNotEmpty) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<int?>(
            key: const Key('entry-project'),
            initialValue: _project,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Project'),
            items: [
              const DropdownMenuItem(child: Text('None')),
              for (final p in projects)
                DropdownMenuItem(value: p.id, child: Text(p.name)),
            ],
            onChanged: (v) => setState(() => _project = v),
          ),
          if (_project != null)
            const Text(
              "Priced at the project's own rate, else the engagement's.",
            ),
        ],
        const SizedBox(height: 12),
        TextField(
          key: const Key('entry-task'),
          controller: _task,
          decoration: const InputDecoration(labelText: 'Task'),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('entry-hours'),
          controller: _hours,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Duration (hours)',
            errorText: _hours.text.isNotEmpty && minutes == null
                ? 'Enter hours, like 1.5 or 1:30'
                : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final h in [2, 4, 8])
              ChoiceChip(
                key: Key('entry-${h}h'),
                label: Text('${h}h'),
                selected: minutes == h * 60,
                onSelected: (_) => setState(() => _hours.text = '$h'),
              ),
            if (minutes != null)
              Tag(
                '= ${daysText(minutes, perDay: rate?.minutesPerDay ?? 480)} '
                'day',
                tone: Tone.success,
              ),
          ],
        ),
        SwitchListTile(
          key: const Key('entry-billable'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Billable'),
          value: _billable,
          onChanged: (v) => setState(() => _billable = v),
        ),
        if (client != null) ...[
          const SizedBox(height: 8),
          // Owner decision (23 Dec 2026): Default is the client's colour,
          // shown once.
          ColourRow(
            key: const Key('entry-colour'),
            defaultColour: clientColour(client),
            defaultKey: clientColourKey(client),
            selected: _colour,
            onChanged: (key) => setState(() => _colour = key),
          ),
        ],
        const SizedBox(height: 8),
        Text('RATE', style: theme.textTheme.labelMedium),
        const SizedBox(height: 4),
        if (rate == null)
          Text(
            project != null
                ? 'No day or hourly rate set for this engagement yet.'
                : 'No day rate set for this client on this date.',
          )
        else ...[
          Text(
            '${formatMoney(Money(rate.amountMinor, currency: rate.currency), alwaysShowMinorUnits: true)} / ${rate.unit}',
            key: const Key('entry-rate'),
            style: theme.textTheme.titleMedium,
          ),
          Text(
            rate.projectRate
                ? "The project's own rate · read-only"
                : rate.unit == 'hour'
                ? 'From rate set ${shortDate(rate.effectiveFrom)} '
                      '${rate.effectiveFrom.year} · hourly · read-only'
                : 'From rate set ${shortDate(rate.effectiveFrom)} '
                      '${rate.effectiveFrom.year} · '
                      '${hoursText(rate.minutesPerDay)}h day · read-only',
          ),
          if (minutes != null && _billable)
            Text(
              'This entry: '
              '${formatMoney(Money(rate.amountFor(minutes), currency: rate.currency), alwaysShowMinorUnits: true)}',
              key: const Key('entry-amount'),
              style: theme.textTheme.titleMedium,
            ),
        ],
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: Layout.minTouch,
          child: FilledButton(
            key: const Key('entry-save'),
            onPressed: canSave
                ? () => _run(
                    (t) => t.log(
                      clientId: client,
                      day: widget.day,
                      minutes: minutes,
                      task: _task.text.trim(),
                      billable: _billable,
                      engagementId: _engagement,
                      engagementProjectId: _project,
                      colour: _colour == clientColourKey(client)
                          ? null
                          : _colour,
                    ),
                  )
                : null,
            child: const Text('Save', maxLines: 1),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: Layout.minTouch,
          child: OutlinedButton(
            key: const Key('entry-timer'),
            onPressed: client != null && hasTask && !_busy
                ? () => _run(
                    (t) => t.start(clientId: client, task: _task.text.trim()),
                  )
                : null,
            child: const Text('Start a timer instead', maxLines: 1),
          ),
        ),
      ],
    );
  }
}

/// The client a sheet's entry or expense is for.
class ClientPicker extends StatelessWidget {
  const ClientPicker({
    required this.clients,
    required this.value,
    required this.onChanged,
    super.key,
  });

  final List<ClientView> clients;
  final int? value;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<int>(
    initialValue: value,
    isExpanded: true,
    decoration: const InputDecoration(labelText: 'Client'),
    items: [
      for (final c in clients)
        DropdownMenuItem(value: c.id, child: Text(c.name)),
    ],
    onChanged: onChanged,
  );
}
