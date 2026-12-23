import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_formats.dart';
import '../../../domain/time/work_calendar.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/form_sheet_parts.dart';
import '../../../shared/widgets/ledger.dart';
import '../../../shared/widgets/ledger_page.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/calendar_palette.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/timesheet_providers.dart';
import 'ledger_parts.dart';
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
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall!.copyWith(
      color: PesaColors.of(context).textMuted,
    );
    final clients = <int, String>{
      for (final d in days)
        for (final e in byDay[d]!) e.clientId: e.clientName,
    };
    return Scaffold(
      appBar: AppBar(title: const Text('Calendar')),
      body: ListView(
        padding: ledgerList(context),
        children: [
          LedgerPadded(
            SegmentedButton<CalendarSpan>(
              key: const Key('calendar-span'),
              showSelectedIcon: false,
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
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                IconButton(
                  key: const Key('calendar-prev'),
                  tooltip: 'Earlier ${_span.label.toLowerCase()}',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () =>
                      setState(() => _anchor = _span.step(anchor, -1)),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        title,
                        key: const Key('calendar-title'),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        'Total ${hoursAndMinutes(total)}',
                        key: const Key('calendar-total'),
                        textAlign: TextAlign.center,
                        style: muted,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('calendar-next'),
                  tooltip: 'Later ${_span.label.toLowerCase()}',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () =>
                      setState(() => _anchor = _span.step(anchor, 1)),
                ),
              ],
            ),
          ),
          if (running != null)
            RunningTimerCard(running, now: now)
          else
            LedgerPadded(
              top: 8,
              SizedBox(
                height: Layout.minTouch,
                child: OutlinedButton(
                  key: const Key('calendar-timer'),
                  onPressed: () => showTimeEntrySheet(context, day: today),
                  child: const Text('Start timer'),
                ),
              ),
            ),
          if (_span == CalendarSpan.month && loaded.hasValue)
            _MonthGrid(
              from: range.from,
              to: range.to,
              today: today,
              byDay: byDay,
              onDay: (d) => setState(() {
                _anchor = d;
                _span = CalendarSpan.day;
              }),
            ),
          if (loaded.hasError && !loaded.hasValue)
            LedgerPadded(
              ErrorView(
                'Time entries could not load.',
                onRetry: () => ref.invalidate(timesheetProvider),
              ),
            )
          else if (!loaded.hasValue)
            const LoadingView()
          else if (days.isEmpty)
            const LedgerPadded(EmptyNote('No time logged here.'))
          else
            for (final d in days) ...[
              LedgerSection(
                '${weekdayName(d).substring(0, 3)} ${shortDate(d)}',
                note: hoursAndMinutes(
                  byDay[d]!.fold<int>(0, (s, e) => s + e.minutes),
                ),
              ),
              for (final (i, e) in (byDay[d]!..sort(_byStart)).indexed) ...[
                if (i > 0) const LedgerHair(indent: true),
                _EntryTile(e),
              ],
            ],
          if (clients.isNotEmpty)
            LedgerPadded(
              top: 18,
              Wrap(
                key: const Key('calendar-key'),
                spacing: 14,
                runSpacing: 6,
                children: [
                  for (final MapEntry(key: id, value: name) in clients.entries)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ClientDot(id, size: 8),
                        const SizedBox(width: 6),
                        Text(name, style: muted),
                      ],
                    ),
                ],
              ),
            ),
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
    return LedgerRow(
      key: Key('calendar-entry-${e.id}'),
      leading: SizedBox(
        width: 36,
        child: Center(child: ClientDot(e.clientId, colour: e.colour)),
      ),
      title: e.task,
      subtitle: '${e.clientName} · $when',
      value: hoursAndMinutes(e.minutes),
      onTap: e.billed || e.running
          ? null
          : () => showAppSheet<void>(
              context: context,
              builder: (_) => _TimesSheet(e),
            ),
    );
  }
}

/// The month as a grid, each day with a dot in the colour of each client
/// worked for; a day opens on its own.
class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.from,
    required this.to,
    required this.today,
    required this.byDay,
    required this.onDay,
  });

  final CalendarDate from;
  final CalendarDate to;
  final CalendarDate today;
  final Map<CalendarDate, List<EntryView>> byDay;
  final ValueChanged<CalendarDate> onDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final small = theme.textTheme.labelSmall!.copyWith(color: colors.textMuted);
    final lead = from.weekday - 1;
    final count = to.day;
    final cells = <Widget>[
      for (final h in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
        ExcludeSemantics(
          child: Center(child: Text(h, style: small)),
        ),
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var i = 0; i < count; i++) _day(context, from.addDays(i)),
    ];
    return Padding(
      key: const Key('calendar-month-grid'),
      padding: const EdgeInsets.fromLTRB(ledgerGutter, 16, ledgerGutter, 0),
      child: Column(
        children: [
          for (var r = 0; r * 7 < cells.length; r++)
            Row(
              children: [
                for (var c = 0; c < 7; c++)
                  Expanded(
                    child: r * 7 + c < cells.length
                        ? cells[r * 7 + c]
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _day(BuildContext context, CalendarDate d) {
    final theme = Theme.of(context);
    final list = byDay[d] ?? const <EntryView>[];
    // Each entry's own colour, or its client's (owner decision, 23 Dec
    // 2026); each colour once.
    final dots = {
      for (final e in list)
        calendarColour(e.colour) ?? clientColour(e.clientId),
    }.take(3);
    final names = {for (final e in list) e.clientName};
    final isToday = d == today;
    return Semantics(
      button: true,
      label:
          '${weekdayName(d)} ${shortDate(d)}'
          '${names.isEmpty ? '' : ', ${names.join(', ')}'}',
      excludeSemantics: true,
      child: InkWell(
        key: Key('calendar-day-${d.day}'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => onDay(d),
        child: SizedBox(
          height: 52,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: isToday
                    ? BoxDecoration(
                        shape: BoxShape.circle,
                        color: theme.colorScheme.primary,
                      )
                    : null,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${d.day}',
                    maxLines: 1,
                    style: theme.textTheme.bodyMedium!.copyWith(
                      color: isToday ? theme.colorScheme.onPrimary : null,
                      fontWeight: isToday ? FontWeight.w700 : null,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              SizedBox(
                height: 6,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final colour in dots)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colour,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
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
