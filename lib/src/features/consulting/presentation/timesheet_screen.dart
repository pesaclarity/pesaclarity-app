import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/time/clock.dart';
import '../../../domain/hours/hours.dart';
import '../../../domain/time/calendar.dart';
import '../../../domain/time/date_formats.dart';
import '../../../routing/app_routes.dart';
import '../../../shared/adaptive/adaptive.dart';
import '../../../shared/widgets/app_sheet.dart';
import '../../../shared/widgets/beside_or_under.dart';
import '../../../shared/widgets/figures.dart';
import '../../../shared/widgets/marks.dart';
import '../../../shared/widgets/states.dart';
import '../../../theme/layout.dart';
import '../../../theme/pesa_colors.dart';
import '../application/timesheet_providers.dart';
import 'time_entry_sheet.dart';

/// The consulting timesheet (mockup 10): a week of entries by day with
/// the running timer, several entries selected and edited at once, and
/// the month in hours and exact days with "Bill" for each client.
class TimesheetScreen extends ConsumerStatefulWidget {
  const TimesheetScreen({this.month = false, super.key});

  /// Opens on the month.
  final bool month;

  @override
  ConsumerState<TimesheetScreen> createState() => _TimesheetScreenState();
}

class _TimesheetScreenState extends ConsumerState<TimesheetScreen> {
  late bool _month = widget.month;
  late CalendarDate _day = CalendarDate.local(ref.read(clockProvider)());
  final _selected = <int>{};

  ({CalendarDate from, CalendarDate to}) get _range {
    if (_month) {
      final first = CalendarDate(_day.year, _day.month, 1);
      final next = YearMonth(_day.year, _day.month + 1);
      return (
        from: first,
        to: CalendarDate(next.year, next.month, 1).addDays(-1),
      );
    }
    final from = weekStart(_day);
    return (from: from, to: from.addDays(6));
  }

  void _move(int step) => setState(() {
    _selected.clear();
    _day = _month
        ? CalendarDate(
            YearMonth(_day.year, _day.month + step).year,
            YearMonth(_day.year, _day.month + step).month,
            1,
          )
        : _day.addDays(7 * step);
  });

  /// The one client of the selected entries when they are all unbilled
  /// and billable (mockup 07 from the timesheet).
  int? _billable(List<EntryView>? entries) {
    if (_selected.isEmpty || entries == null) return null;
    final picked = [
      for (final e in entries)
        if (_selected.contains(e.id)) e,
    ];
    if (picked.length != _selected.length) return null;
    if (picked.any((e) => e.billed || !e.billable || e.running)) return null;
    final clients = {for (final e in picked) e.clientId};
    return clients.length == 1 ? clients.single : null;
  }

  @override
  Widget build(BuildContext context) {
    final range = _range;
    final loaded = ref.watch(timesheetProvider(range));
    final entries = loaded.value;
    final now = ref.watch(clockProvider)();
    final title = _month
        ? '${monthName(YearMonth(_day.year, _day.month))} ${_day.year}'
        : '${shortDate(range.from)} – ${shortDate(range.to)}';
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _selected.isEmpty ? 'Timesheet' : '${_selected.length} selected',
        ),
        actions: [
          if (_billable(entries) case final client?)
            IconButton(
              key: const Key('timesheet-bill'),
              tooltip: 'Invoice selected',
              icon: const Icon(Icons.request_quote_outlined),
              onPressed: () => context.push(
                AppRoutes.consultingToInvoice(client, entries: _selected),
              ),
            ),
          if (_selected.isNotEmpty)
            IconButton(
              key: const Key('timesheet-clear'),
              tooltip: 'Clear selection',
              icon: const Icon(Icons.close),
              onPressed: () => setState(_selected.clear),
            )
          else ...[
            IconButton(
              key: const Key('timesheet-calendar'),
              tooltip: 'Calendar',
              icon: const Icon(Icons.calendar_month_outlined),
              onPressed: () => context.push(AppRoutes.consultingCalendar),
            ),
            IconButton(
              key: const Key('timesheet-home'),
              tooltip: 'Consulting overview',
              icon: const Icon(Icons.dashboard_outlined),
              onPressed: () => context.push(AppRoutes.consultingHome),
            ),
            IconButton(
              key: const Key('timesheet-invoices'),
              tooltip: 'Invoices',
              icon: const Icon(Icons.description_outlined),
              onPressed: () => context.push(AppRoutes.consultingInvoices),
            ),
            IconButton(
              key: const Key('timesheet-expenses'),
              tooltip: 'Expenses',
              icon: const Icon(Icons.receipt),
              onPressed: () => context.push(AppRoutes.consultingExpenses),
            ),
            AddButton(
              key: const Key('timesheet-add'),
              tooltip: 'New entry',
              onPressed: () => showTimeEntrySheet(context, day: _day),
            ),
          ],
          const SizedBox(width: 8),
        ],
      ),
      body: ListView(
        padding: Layout.screenList(context),
        children: [
          AdaptiveSegmented<bool>(
            key: const Key('timesheet-week-month'),
            segments: const [(false, 'Week'), (true, 'Month')],
            selected: _month,
            showSelectedIcon: false,
            onChanged: (m) => setState(() {
              _selected.clear();
              _month = m;
            }),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                key: const Key('timesheet-back'),
                tooltip: _month ? 'Month before' : 'Week before',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => _move(-1),
              ),
              Expanded(
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                key: const Key('timesheet-next'),
                tooltip: _month ? 'Month after' : 'Week after',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => _move(1),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (entries == null)
            loaded.hasError
                ? ErrorView(
                    'Your timesheet could not load.',
                    onRetry: () => ref.invalidate(timesheetProvider(range)),
                  )
                : const LoadingView(inList: true)
          else ...[
            for (final e in entries)
              if (e.running) RunningTimerCard(e, now: now),
            if (_month)
              _MonthTotals(entries, month: YearMonth(_day.year, _day.month))
            else
              ..._week(entries),
          ],
        ],
      ),
      bottomNavigationBar: _selected.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(Layout.gutter),
                child: SizedBox(
                  width: double.infinity,
                  height: Layout.minTouch,
                  child: FilledButton(
                    key: const Key('timesheet-edit'),
                    onPressed: () => _bulkEdit(context),
                    child: Text(
                      'Edit ${_selected.length} '
                      '${_selected.length == 1 ? 'entry' : 'entries'}',
                      maxLines: 1,
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  List<Widget> _week(List<EntryView> entries) {
    final theme = Theme.of(context);
    final shown = [
      for (final e in entries)
        if (!e.running) e,
    ];
    if (shown.isEmpty) {
      return [
        const EmptyNote('No time this week yet. Tap + to log some.'),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          height: Layout.minTouch,
          child: OutlinedButton(
            key: const Key('timesheet-copy'),
            onPressed: _copyLastWeek,
            child: const Text('Copy last week', maxLines: 1),
          ),
        ),
      ];
    }
    final days = <CalendarDate, List<EntryView>>{};
    for (final e in shown) {
      (days[e.day] ??= []).add(e);
    }
    return [
      for (final MapEntry(key: day, value: list) in days.entries) ...[
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Layout.cardPadding,
                  ),
                  child: Text(
                    '${weekdayName(day).substring(0, 3).toUpperCase()} ${shortDate(day).toUpperCase()}'
                    ' · ${hoursText(list.fold(0, (s, e) => s + e.minutes))}H',
                    style: theme.textTheme.labelMedium,
                  ),
                ),
                for (final e in list) _entryTile(e),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
      ],
    ];
  }

  Widget _entryTile(EntryView e) {
    final selected = _selected.contains(e.id);
    void toggle() =>
        setState(() => selected ? _selected.remove(e.id) : _selected.add(e.id));
    return ListTile(
      key: Key('entry-${e.id}'),
      selected: selected,
      leading: _selected.isEmpty
          ? null
          : Checkbox(value: selected, onChanged: (_) => toggle()),
      title: BesideOrUnder(
        gap: 8,
        lead: Text(e.task),
        end: Text('${hoursText(e.minutes)}h'),
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            Text(e.clientName),
            Tag(
              e.billable ? 'Billable' : 'Non-billable',
              tone: e.billable ? Tone.success : Tone.info,
            ),
            if (e.billable) Tag(e.billed ? 'Billed' : 'Unbilled'),
          ],
        ),
      ),
      onLongPress: e.billed ? null : toggle,
      onTap: _selected.isEmpty || e.billed ? null : toggle,
    );
  }

  Future<void> _copyLastWeek() async {
    final n = await ref
        .read(timesheetActionsProvider)
        .copyLastWeek(weekStart(_day));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          n == 0
              ? 'Nothing to copy from last week'
              : 'Copied $n ${n == 1 ? 'entry' : 'entries'}',
        ),
      ),
    );
  }

  Future<void> _bulkEdit(BuildContext context) async {
    final ids = _selected.toList();
    final changed = await showAppSheet<bool>(
      context: context,
      builder: (_) => _BulkEditSheet(ids),
    );
    if (changed ?? false) setState(_selected.clear);
  }
}

class _BulkEditSheet extends ConsumerStatefulWidget {
  const _BulkEditSheet(this.ids);
  final List<int> ids;

  @override
  ConsumerState<_BulkEditSheet> createState() => _BulkEditSheetState();
}

class _BulkEditSheetState extends ConsumerState<_BulkEditSheet> {
  bool _billable = true;

  @override
  Widget build(BuildContext context) {
    final n = widget.ids.length;
    final t = ref.read(timesheetActionsProvider);
    return SheetBody(
      title: 'Edit $n ${n == 1 ? 'entry' : 'entries'}',
      children: [
        SwitchListTile(
          key: const Key('bulk-billable'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Billable'),
          value: _billable,
          onChanged: (v) => setState(() => _billable = v),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: Layout.minTouch,
          child: FilledButton(
            key: const Key('bulk-apply'),
            onPressed: () async {
              await t.edit(widget.ids, billable: _billable);
              if (context.mounted) Navigator.of(context).pop(true);
            },
            child: const Text('Apply', maxLines: 1),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: Layout.minTouch,
          child: OutlinedButton(
            key: const Key('bulk-delete'),
            onPressed: () async {
              await t.delete(widget.ids);
              if (context.mounted) Navigator.of(context).pop(true);
            },
            child: Text('Delete $n', maxLines: 1),
          ),
        ),
      ],
    );
  }
}

/// The running timer with its clock and Stop.
class RunningTimerCard extends ConsumerWidget {
  const RunningTimerCard(this.entry, {super.key, required this.now});
  final EntryView entry;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = PesaColors.of(context);
    final elapsed = now.difference(entry.timerStartedAt!);
    final clock =
        '${elapsed.inHours.toString().padLeft(2, '0')}:'
        '${(elapsed.inMinutes % 60).toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: colors.success),
          borderRadius: BorderRadius.circular(Layout.panelRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Layout.cardPadding),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BesideOrUnder(
                gap: 8,
                lead: Text(
                  'Running · ${entry.task}',
                  style: theme.textTheme.titleMedium,
                ),
                end: Text(
                  clock,
                  key: const Key('timer-clock'),
                  style: theme.textTheme.headlineSmall,
                ),
              ),
              Text(entry.clientName),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                height: Layout.minTouch,
                child: OutlinedButton(
                  key: const Key('timer-stop'),
                  onPressed: () =>
                      ref.read(timesheetActionsProvider).stop(entry.id),
                  child: const Text('Stop timer', maxLines: 1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MonthTotals extends ConsumerWidget {
  const _MonthTotals(this.entries, {required this.month});
  final List<EntryView> entries;
  final YearMonth month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final done = [
      for (final e in entries)
        if (!e.running) e,
    ];
    if (done.isEmpty) {
      return const EmptyNote('No time logged this month.');
    }
    int sum(Iterable<EntryView> l) => l.fold(0, (s, e) => s + e.minutes);
    final billable = done.where((e) => e.billable);
    final unbilled = billable.where((e) => !e.billed);
    final byClient = <int, List<EntryView>>{};
    for (final e in done) {
      (byClient[e.clientId] ??= []).add(e);
    }
    final total = sum(done);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(Layout.cardPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${hoursText(total)} h',
                  key: const Key('month-hours'),
                  style: theme.textTheme.displaySmall,
                ),
                Text(
                  '= ${daysLabel(total)} at 8h a day · '
                  '${done.length} entries',
                ),
                const SizedBox(height: 8),
                LabelValueRow(
                  label: 'Billable',
                  detail: '${billable.length} entries',
                  value:
                      '${hoursText(sum(billable))} h · '
                      '${daysLabel(sum(billable))}',
                ),
                LabelValueRow(
                  label: 'Non-billable',
                  detail: 'not on invoice',
                  value: '${hoursText(total - sum(billable))} h',
                ),
                LabelValueRow(
                  label: 'Unbilled',
                  detail: 'ready to invoice',
                  value: '${hoursText(sum(unbilled))} h',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (final MapEntry(key: id, value: list) in byClient.entries) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(Layout.cardPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    list.first.clientName.toUpperCase(),
                    style: theme.textTheme.labelMedium,
                  ),
                  for (final MapEntry(key: task, value: minutes) in {
                    for (final e in list)
                      e.task: list
                          .where((x) => x.task == e.task)
                          .fold(0, (s, x) => s + x.minutes),
                  }.entries)
                    LabelValueRow(
                      label: task,
                      value: '${hoursText(minutes)} h · ${daysLabel(minutes)}',
                    ),
                  const SizedBox(height: 8),
                  if (list.any((e) => e.billable && !e.billed))
                    SizedBox(
                      width: double.infinity,
                      height: Layout.minTouch,
                      child: FilledButton(
                        key: Key('month-bill-$id'),
                        onPressed: () async {
                          final invoice = await ref
                              .read(timesheetActionsProvider)
                              .billMonth(id, month);
                          if (context.mounted) {
                            await context.push(
                              AppRoutes.consultingInvoice(invoice),
                            );
                          }
                        },
                        child: Text('Bill ${monthName(month)}', maxLines: 1),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }
}
