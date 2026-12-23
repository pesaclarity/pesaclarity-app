import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/consulting_billing_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/time/calendar.dart';
import 'billing_providers.dart' show periodRequestId;

/// A consulting client as the screens show it.
class ClientView {
  const ClientView({
    required this.id,
    required this.name,
    required this.currency,
    this.kraPin,
  });

  final int id;
  final String name;
  final String? currency;
  final String? kraPin;
}

/// One time entry on the timesheet.
class EntryView {
  const EntryView({
    required this.id,
    required this.clientId,
    required this.clientName,
    required this.task,
    required this.day,
    required this.minutes,
    required this.billable,
    required this.billed,
    this.timerStartedAt,
    this.startedAt,
    this.endedAt,
    this.colour,
  });

  final int id;

  /// Its colour on the Work calendar, as a palette key; null for the
  /// client's.
  final String? colour;
  final int clientId;
  final String clientName;
  final String task;
  final CalendarDate day;
  final int minutes;
  final bool billable;

  /// On an invoice: kept as billed, not edited.
  final bool billed;

  /// Set while the timer runs.
  final DateTime? timerStartedAt;

  /// When the work started and ended, if known (context only).
  final DateTime? startedAt;
  final DateTime? endedAt;

  bool get running => timerStartedAt != null;
}

/// A dated day rate.
class DayRateView {
  const DayRateView({
    required this.amountMinor,
    required this.currency,
    required this.effectiveFrom,
    required this.minutesPerDay,
    this.unit = 'day',
    this.projectRate = false,
  });

  final int amountMinor;

  /// `day` or `hour`; an hourly rate has [minutesPerDay] 60.
  final String unit;

  /// The engagement project's own rate rather than a dated rate set.
  final bool projectRate;
  final String currency;
  final CalendarDate effectiveFrom;
  final int minutesPerDay;

  /// [minutes] at this rate, exact to the cent (half away from zero).
  int amountFor(int minutes) {
    final n = BigInt.from(minutes) * BigInt.from(amountMinor);
    final d = BigInt.from(minutesPerDay);
    final q = n ~/ d;
    return (n.remainder(d) * BigInt.two >= d ? q + BigInt.one : q).toInt();
  }
}

/// The consulting clients, by name.
final consultingClientsProvider = FutureProvider<List<ClientView>>((ref) async {
  ref.watch(ledgerChangesProvider);
  final rows = await ref.watch(consultingBillingRepositoryProvider).clients();
  return [
    for (final c in rows)
      ClientView(
        id: c.id,
        name: c.name,
        currency: c.defaultCurrency,
        kraPin: c.kraPin,
      ),
  ];
});

/// Time entries from [range].from to [range].to, both days included.
final timesheetProvider =
    FutureProvider.family<
      List<EntryView>,
      ({CalendarDate from, CalendarDate to})
    >((ref, range) async {
      ref.watch(ledgerChangesProvider);
      final repo = ref.watch(consultingBillingRepositoryProvider);
      final clients = {
        for (final c in await ref.watch(consultingClientsProvider.future))
          c.id: c.name,
      };
      final rows = await repo.entries(from: range.from, to: range.to);
      return [
        for (final h in rows)
          EntryView(
            id: h.id,
            clientId: h.clientId!,
            clientName: clients[h.clientId] ?? h.client,
            task: h.task ?? h.what,
            day: CalendarDate.local(h.day),
            minutes: h.minutes,
            billable: h.billable,
            billed: h.invoiceId != null,
            timerStartedAt: h.timerStartedAt,
            startedAt: h.startedAt,
            endedAt: h.endedAt,
            colour: h.colour,
          ),
      ];
    });

/// [key].client's day rate on [key].day; null when none is set.
final dayRateProvider =
    FutureProvider.family<DayRateView?, ({int client, CalendarDate day})>((
      ref,
      key,
    ) async {
      final r = await ref
          .watch(consultingBillingRepositoryProvider)
          .rateOn(key.client, key.day);
      return r == null
          ? null
          : DayRateView(
              amountMinor: r.amountMinor,
              currency: r.currency,
              effectiveFrom: dayOf(r.effectiveFrom),
              minutesPerDay: r.minutesPerDay,
            );
    });

/// The rate an entry on engagement project [key].project on [key].day is
/// priced with (schema 87): the project's own rate, else the engagement's;
/// null when the engagement has no day or hourly rate yet.
final projectRateProvider =
    FutureProvider.family<DayRateView?, ({int project, CalendarDate day})>((
      ref,
      key,
    ) async {
      ref.watch(ledgerChangesProvider);
      final repo = ref.watch(consultingBillingRepositoryProvider);
      try {
        final r = await repo.projectRateOn(key.project, key.day);
        return DayRateView(
          amountMinor: r.rate.amountMinor,
          currency: r.rate.currency,
          effectiveFrom: r.rate.effectiveFrom,
          minutesPerDay: r.rate.minutesPerDay,
          unit: r.unit,
          projectRate: r.rateId == null,
        );
      } on StateError {
        return null;
      }
    });

/// Changes to the timesheet.
class Timesheet {
  Timesheet(this._ref);
  final Ref _ref;

  ConsultingBillingRepository get _repo =>
      _ref.read(consultingBillingRepositoryProvider);
  DateTime get _now => _ref.read(clockProvider)();

  Future<void> _done() async => _ref.invalidate(timesheetProvider);

  Future<void> log({
    required int clientId,
    required CalendarDate day,
    required int minutes,
    required String task,
    bool billable = true,
    int? engagementId,
    int? engagementProjectId,
    String? colour,
  }) async {
    final id = await _repo.logTime(
      clientId: clientId,
      date: day,
      minutes: minutes,
      task: task,
      billable: billable,
      engagementId: engagementId,
      engagementProjectId: engagementProjectId,
      at: _now,
    );
    if (colour != null) await _repo.setEntryColour([id], colour);
    await _done();
  }

  Future<void> start({required int clientId, required String task}) async {
    await _repo.startTimer(clientId: clientId, task: task, at: _now);
    await _done();
  }

  /// Sets or clears when entry [id] started and ended; minutes stay.
  Future<void> setTimes(int id, DateTime? startedAt, DateTime? endedAt) async {
    await _repo.setWorkTimes(id, startedAt, endedAt);
    await _done();
  }

  Future<void> stop(int id) async {
    await _repo.stopTimer(id, at: _now);
    await _done();
  }

  Future<void> edit(List<int> ids, {bool? billable, String? task}) async {
    await _repo.editEntries(ids, billable: billable, task: task);
    await _done();
  }

  Future<void> delete(List<int> ids) async {
    await _repo.deleteEntries(ids);
    await _done();
  }

  /// Last week's entries again, a week later; how many were copied.
  Future<int> copyLastWeek(CalendarDate weekStart) async {
    final ids = await _repo.copyLastWeek(weekStart: weekStart, at: _now);
    await _done();
    return ids.length;
  }

  /// A draft invoice of [clientId]'s unbilled time and approved expenses
  /// in [month], with KES as the reference; the same draft when asked
  /// again.
  Future<int> billMonth(int clientId, YearMonth month) async {
    final from = _firstOf(month);
    final id = await _repo.draftForPeriod(
      clientId: clientId,
      from: from,
      to: _firstOf(YearMonth(month.year, month.month + 1)).addDays(-1),
      requestId: periodRequestId((
        client: clientId,
        from: from,
        to: _firstOf(YearMonth(month.year, month.month + 1)).addDays(-1),
      )),
      at: _now,
      reference: 'KES',
    );
    await _done();
    return id;
  }
}

CalendarDate _firstOf(YearMonth m) => CalendarDate(m.year, m.month, 1);

/// [minutes] in days of [perDay] minutes, exact: `22`, `0.5`, `1.0625`.
String daysText(int minutes, {int perDay = 480}) {
  final whole = minutes ~/ perDay;
  var rest = minutes % perDay;
  if (rest == 0) return '$whole';
  final digits = StringBuffer();
  for (var i = 0; i < 4 && rest != 0; i++) {
    rest *= 10;
    digits.write(rest ~/ perDay);
    rest %= perDay;
  }
  return '${rest == 0 ? '' : '≈ '}$whole.$digits';
}

/// `1 day`, `0.5 day`, `22 days`.
String daysLabel(int minutes, {int perDay = 480}) {
  final t = daysText(minutes, perDay: perDay);
  return minutes <= perDay ? '$t day' : '$t days';
}

final timesheetActionsProvider = Provider<Timesheet>(Timesheet.new);
