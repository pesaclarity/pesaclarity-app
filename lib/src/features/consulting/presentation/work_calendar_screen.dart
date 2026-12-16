import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_formats.dart';
import '../../../domain/time/work_calendar.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_sheet_parts.dart';
import '../../../shared/widgets/sections.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../application/timesheet_providers.dart';
import 'time_entry_sheet.dart';
import 'timesheet_screen.dart' show RunningTimerCard;

/// Work calendar (doc 07 V3): time entries by Day, Week or Month, with
/// start and end where known, the running timer, and Start timer. Minutes
/// stay what is billed; start and end are context.
class WorkCalendarScreen extends ConsumerStatefulWidget {
  const WorkCalendarScreen({super.key});

  @override
  ConsumerState<WorkCalendarScreen> createState() => _WorkCalendarState();
}

class _WorkCalendarState extends ConsumerState<WorkCalendarScreen> {
  var _span = CalendarSpan.week;
  CalendarDate? _anchor;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(clockProvider)();
    final today = CalendarDate.local(now);
    final anchor = _anchor ?? today;
    final range = _span.range(anchor);
    final loaded = ref.watch(timesheetProvider(range));
    final entries = loaded.value ?? const <EntryView>[];
    final byDay = <CalendarDate, List<EntryView>>{};
    for (final e in entries) {
      (byDay[e.day] ??= []).add(e);
    }
    final days = byDay.keys.toList()..sort();
    final total = entries.fold<int>(0, (s, e) => s + e.minutes);
    final running = entries.where((e) => e.running).firstOrNull;
    final title = range.from == range.to
        ? shortDate(range.from)
        : '${shortDate(range.from)} – ${shortDate(range.to)}';
    return Scaffold(
      appBar: AppBar(title: const Text('Calendar')),
      body: ListView(
        padding: Layout.screenList(context),
        children: [
          SegmentedButton<CalendarSpan>(
            key: const Key('calendar-span'),
            segments: [
              for (final s in CalendarSpan.values)
                ButtonSegment(
                  value: s,
                  label: Text(s.label, key: Key('calendar-span-${s.name}')),
                ),
            ],
            selected: {_span},
            onSelectionChanged: (s) => setState(() => _span = s.single),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                key: const Key('calendar-prev'),
                tooltip: 'Earlier',
                icon: const Icon(Icons.chevron_left),
                onPressed: () =>
                    setState(() => _anchor = _span.step(anchor, -1)),
              ),
              Expanded(
                child: Text(
                  title,
                  key: const Key('calendar-title'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                key: const Key('calendar-next'),
                tooltip: 'Later',
                icon: const Icon(Icons.chevron_right),
                onPressed: () =>
                    setState(() => _anchor = _span.step(anchor, 1)),
              ),
            ],
          ),
          Text(
            'Total ${hoursAndMinutes(total)}',
            key: const Key('calendar-total'),
          ),
          const SizedBox(height: 12),
          if (running != null)
            RunningTimerCard(running, now: now)
          else
            SizedBox(
              height: Layout.minTouch,
              child: OutlinedButton(
                key: const Key('calendar-timer'),
                onPressed: () => showTimeEntrySheet(context, day: today),
                child: const Text('Start timer'),
              ),
            ),
          const SizedBox(height: 12),
          if (loaded.hasError && !loaded.hasValue)
            ErrorView(
              'Time entries could not load.',
              onRetry: () => ref.invalidate(timesheetProvider),
            )
          else if (!loaded.hasValue)
            const LoadingView()
          else if (days.isEmpty)
            const EmptyNote('No time logged here.')
          else
            for (final d in days) ...[
              SectionLabel(
                shortDate(d),
                trailing: Text(
                  hoursAndMinutes(
                    byDay[d]!.fold<int>(0, (s, e) => s + e.minutes),
                  ),
                ),
              ),
              Card(
                child: Column(
                  children: [
                    for (final e in byDay[d]!..sort(_byStart)) _EntryTile(e),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }

  static int _byStart(EntryView a, EntryView b) {
    final x = a.startedAt ?? a.timerStartedAt;
    final y = b.startedAt ?? b.timerStartedAt;
    if (x == null || y == null) {
      return (x == null ? 1 : 0) - (y == null ? 1 : 0);
    }
    return x.compareTo(y);
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile(this.e);

  final EntryView e;

  @override
  Widget build(BuildContext context) {
    final when = switch ((e.startedAt, e.endedAt)) {
      (final s?, final f?) => '${clockTime(s)}–${clockTime(f)}',
      (final s?, null) => 'From ${clockTime(s)}',
      _ when e.running => 'Running since ${clockTime(e.timerStartedAt!)}',
      _ => 'No start or end',
    };
    return ListTile(
      key: Key('calendar-entry-${e.id}'),
      title: Text(e.task),
      subtitle: Text('${e.clientName} · $when'),
      trailing: Text(hoursAndMinutes(e.minutes)),
      onTap: e.billed || e.running
          ? null
          : () => showAppSheet<void>(
              context: context,
              builder: (_) => _TimesSheet(e),
            ),
    );
  }
}

class _TimesSheet extends ConsumerStatefulWidget {
  const _TimesSheet(this.entry);

  final EntryView entry;

  @override
  ConsumerState<_TimesSheet> createState() => _TimesSheetState();
}

class _TimesSheetState extends ConsumerState<_TimesSheet> {
  late final _start = TextEditingController(
    text: widget.entry.startedAt == null
        ? ''
        : clockTime(widget.entry.startedAt!),
  );
  late final _end = TextEditingController(
    text: widget.entry.endedAt == null ? '' : clockTime(widget.entry.endedAt!),
  );
  String? _error;

  @override
  void dispose() {
    _start.dispose();
    _end.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final day = widget.entry.day;
    DateTime? read(TextEditingController c) =>
        c.text.trim().isEmpty ? null : instantAt(day, c.text);
    final start = read(_start);
    final end = read(_end);
    if ((_start.text.trim().isNotEmpty && start == null) ||
        (_end.text.trim().isNotEmpty && end == null)) {
      setState(() => _error = 'Times look like 09:30');
      return;
    }
    try {
      await ref
          .read(timesheetActionsProvider)
          .setTimes(widget.entry.id, start, end);
      if (mounted) Navigator.of(context).pop();
    } on ArgumentError {
      setState(() => _error = 'End must be after start');
    } on StateError catch (e) {
      setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) => SheetBody(
    title: 'Start and end',
    children: [
      Text(
        '${widget.entry.task} · ${hoursAndMinutes(widget.entry.minutes)} '
        'billed either way',
      ),
      const SizedBox(height: 12),
      SheetTextField(
        'times',
        'start',
        'Start',
        _start,
        type: TextInputType.datetime,
      ),
      SheetTextField('times', 'end', 'End', _end, type: TextInputType.datetime),
      SheetSaveFooter(
        prefix: 'times',
        label: 'Save times',
        error: _error,
        onSave: _save,
      ),
    ],
  );
}
