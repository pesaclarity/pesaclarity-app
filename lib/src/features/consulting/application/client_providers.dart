import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/clock.dart';
import '../../../data/database/app_database.dart';
import '../../../data/repositories/consulting_billing_repository.dart';
import '../../../data/repositories/consulting_clients_repository.dart';
import '../../../data/repositories/retainer_schedules_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/consulting/billing/invoice_status.dart';
import '../../../domain/consulting/retainer.dart';
import '../../../domain/time/calendar.dart';
import 'invoice_providers.dart';

import 'timesheet_providers.dart' show consultingClientsProvider;

export '../../../domain/consulting/client_details.dart' show ClientDetails;

/// A client, a merge and a merge suggestion as the screens see them.
typedef ClientRow = ClientRecord;
typedef MergeRow = ClientMergeRecord;
typedef DuplicateSuggestion = MergeSuggestion;

/// A time entry as the picker shows it.
typedef ClientHourEntry = HourEntryRecord;

/// What a client owes in one currency (mockup 05 A).
typedef CurrencyBalance = ({String currency, int owedMinor, int open});

/// One line of a client's activity (mockup 05 C).
class ActivityItem {
  const ActivityItem({
    required this.kind,
    required this.title,
    required this.detail,
    required this.day,
    this.amount,
  });

  /// `invoice`, `payment` or `hours`.
  final String kind;
  final String title;
  final String detail;
  final CalendarDate day;
  final String? amount;
}

/// One client's workspace (mockup 05): one record everything hangs off.
class ClientWorkspaceView {
  const ClientWorkspaceView({
    required this.client,
    required this.balances,
    required this.invoices,
    required this.openInvoices,
    required this.unbilledMinutes,
    required this.payments,
    required this.engagements,
    required this.duplicates,
    required this.activity,
    this.profit = const {},
  });

  final ClientRecord client;

  /// Per invoice currency; never added across currencies.
  final List<CurrencyBalance> balances;
  final int invoices;
  final int openInvoices;
  final int unbilledMinutes;
  final int payments;
  final List<EngagementRecord> engagements;

  /// Possible duplicates of this client, suggested only.
  final List<MergeSuggestion> duplicates;
  final List<ActivityItem> activity;

  /// Invoiced less costs that are not recharged, per currency, to date
  /// (mockup 03 C). Never summed across currencies.
  final Map<String, int> profit;
}

/// Invoiced less non-recharged costs per currency for [clientId]: issued
/// invoices that are not forfeited, less the client's expenses that are
/// not eligible to recharge (recharged ones pass through).
Map<String, int> clientProfit(
  List<InvoiceRowView> rows,
  Iterable<ReimbursableExpenseRecord> expenses,
  int clientId,
) {
  final profit = <String, int>{};
  for (final r in rows) {
    if (r.number == null || r.status == InvoiceStatus.forfeited) continue;
    profit[r.currency] = (profit[r.currency] ?? 0) + r.totalMinor;
  }
  for (final e in expenses) {
    if (e.clientId != clientId || e.eligible) continue;
    profit[e.currency] = (profit[e.currency] ?? 0) - e.amountMinor;
  }
  return profit;
}

final clientWorkspaceProvider = FutureProvider.family<ClientWorkspaceView, int>(
  (ref, clientId) async {
    ref.watch(ledgerChangesProvider);
    final repo = ref.watch(consultingBillingRepositoryProvider);
    final clients = ref.watch(consultingClientsRepositoryProvider);
    final today = CalendarDate.local(ref.watch(clockProvider)());
    final client = await repo.client(clientId);
    final rows = await ref.watch(invoiceRowsProvider(clientId).future);
    final owed = <String, (int, int)>{};
    for (final r in rows) {
      if (r.number == null || r.status == InvoiceStatus.forfeited) continue;
      final (m, n) = owed[r.currency] ?? (0, 0);
      owed[r.currency] = (
        m + r.outstandingMinor,
        n + (r.outstandingMinor > 0 ? 1 : 0),
      );
    }
    final activity = <ActivityItem>[];
    var payments = 0;
    for (final r in rows) {
      if (r.number == null) continue;
      final inv = await repo.invoice(r.id);
      activity.add(
        ActivityItem(
          kind: 'invoice',
          title: '${r.number} sent',
          detail: r.daysLate != null && r.daysLate! > 0
              ? '${r.daysLate} days late'
              : r.status.name,
          day: CalendarDate.local(inv.issuedOn),
          amount: moneyText(r.totalMinor, r.currency),
        ),
      );
      for (final p in await repo.paymentsOf(r.id)) {
        if (p.reversesId != null) continue;
        payments++;
        activity.add(
          ActivityItem(
            kind: 'payment',
            title: p.kind == 'withheldTax'
                ? 'Withholding on ${r.number}'
                : 'Payment on ${r.number}',
            detail: p.kind ?? 'cash',
            day: CalendarDate.local(p.paidOn),
            amount: moneyText(p.appliedMinor, r.currency),
          ),
        );
      }
    }
    final entries = await repo.entries(
      from: CalendarDate(2000, 1, 1),
      to: today,
    );
    var unbilled = 0;
    for (final h in entries) {
      if (h.clientId != clientId || h.timerStartedAt != null) continue;
      if (h.billable && h.invoiceId == null) unbilled += h.minutes;
      activity.add(
        ActivityItem(
          kind: 'hours',
          title: '${hoursOf(h.minutes)} h logged',
          detail: h.task ?? h.what,
          day: CalendarDate.local(h.day),
          amount: h.invoiceId == null ? 'unbilled' : 'billed',
        ),
      );
    }
    activity.sort((a, b) => b.day.compareTo(a.day));
    final suggestions = await clients.suggestions();
    return ClientWorkspaceView(
      profit: clientProfit(rows, await repo.expenses(), clientId),
      client: client,
      balances: [
        for (final MapEntry(key: c, value: (m, n)) in owed.entries)
          (currency: c, owedMinor: m, open: n),
      ],
      invoices: rows.where((r) => r.number != null).length,
      openInvoices: rows
          .where((r) => r.number != null && r.outstandingMinor > 0)
          .length,
      unbilledMinutes: unbilled,
      payments: payments,
      engagements: await clients.engagementsOf(clientId),
      duplicates: [
        for (final s in suggestions)
          if (s.keep.id == clientId || s.merge.id == clientId) s,
      ],
      activity: activity,
    );
  },
);

/// `6.0`: minutes as hours to one decimal.
String hoursOf(int minutes) => (minutes / 60).toStringAsFixed(1);

/// Money as the consulting screens write it.
String moneyText(int minor, String currency) =>
    formatMoney(Money(minor, currency: currency), alwaysShowMinorUnits: true);

/// An engagement's money and hours (mockup 06 A, B).
class EngagementView {
  const EngagementView({
    required this.engagement,
    required this.clientName,
    required this.budgetMinor,
    required this.billedMinor,
    required this.collectedMinor,
    required this.loggedMinutes,
    required this.unbilledMinutes,
    required this.toRecharge,
    required this.recharged,
    this.retainer = const [],
    this.runsOutOn,
    this.paceKnown = false,
  });

  /// The retainer schedule, newest month first (mockup 06 C).
  final List<RetainerMonth> retainer;

  /// "At current pace": when billing at the pace so far uses the budget;
  /// null when there is no pace yet ([paceKnown] false).
  final CalendarDate? runsOutOn;
  final bool paceKnown;

  final EngagementRecord engagement;
  final String clientName;
  final int budgetMinor;

  /// Issued invoices for it, in its currency.
  final int billedMinor;

  /// Applied to those invoices so far.
  final int collectedMinor;
  final int loggedMinutes;
  final int unbilledMinutes;
  final List<ReimbursableExpenseRecord> toRecharge;
  final List<ReimbursableExpenseRecord> recharged;

  int get leftToBillMinor => budgetMinor - billedMinor;
}

/// One month of a retainer, its status worked out from its invoice.
class RetainerMonth {
  const RetainerMonth({
    required this.period,
    required this.amountMinor,
    required this.currency,
    required this.status,
    this.invoiceNumber,
    this.invoiceId,
  });

  final String period;
  final int amountMinor;
  final String currency;
  final RetainerStatus status;
  final String? invoiceNumber;

  /// The invoice linked to the month, drafted or issued; null when none.
  final int? invoiceId;

  /// Linked to an invoice that is still a draft: it can be unlinked.
  bool get linkedDraft => invoiceId != null && invoiceNumber == null;
}

final engagementProvider = FutureProvider.family<EngagementView, int>((
  ref,
  id,
) async {
  ref.watch(ledgerChangesProvider);
  final repo = ref.watch(consultingBillingRepositoryProvider);
  final clients = ref.watch(consultingClientsRepositoryProvider);
  final e = await clients.engagement(id);
  final ids = await clients.engagementInvoiceIds(id);
  final rows = await ref.watch(invoiceRowsProvider(e.clientId).future);
  var billed = 0;
  var collected = 0;
  for (final r in rows) {
    if (!ids.contains(r.id) || r.number == null) continue;
    if (r.currency != e.currency) continue; // Never blended.
    billed += r.totalMinor;
    collected += r.paidMinor;
  }
  final entries = await clients.engagementEntries(id);
  final byId = {for (final r in rows) r.id: r};
  final retainer = [
    for (final m
        in await ref.watch(retainerSchedulesRepositoryProvider).schedule(id))
      RetainerMonth(
        period: m.period,
        amountMinor: m.amountMinor,
        currency: m.currency,
        invoiceNumber: byId[m.invoiceId]?.number,
        invoiceId: m.invoiceId,
        status: retainerStatus(
          hasInvoice: byId[m.invoiceId]?.number != null,
          totalMinor: byId[m.invoiceId]?.totalMinor ?? 0,
          paidMinor: byId[m.invoiceId]?.paidMinor ?? 0,
        ),
      ),
  ];
  final budgetMinor = await clients.engagementBudget(id);
  final runsOut = budgetRunsOut(
    budgetMinor: budgetMinor,
    usedMinor: billed,
    since: CalendarDate.local(e.createdAt),
    today: CalendarDate.local(ref.watch(clockProvider)()),
  );
  final toRecharge = <ReimbursableExpenseRecord>[];
  final recharged = <ReimbursableExpenseRecord>[];
  for (final x in await repo.expenses(clientId: e.clientId)) {
    if (x.engagementId != id || !x.eligible) continue;
    (await repo.expenseInvoice(x.id) == null ? toRecharge : recharged).add(x);
  }
  return EngagementView(
    engagement: e,
    clientName: e.clientId == null
        ? e.client
        : (await repo.client(e.clientId!)).name,
    budgetMinor: budgetMinor,
    billedMinor: billed,
    retainer: retainer,
    runsOutOn: runsOut,
    paceKnown: runsOut != null,
    collectedMinor: collected,
    loggedMinutes: entries.fold(0, (s, h) => s + h.minutes),
    unbilledMinutes: [
      for (final h in entries)
        if (h.billable && h.invoiceId == null) h.minutes,
    ].fold(0, (s, m) => s + m),
    toRecharge: toRecharge,
    recharged: recharged,
  );
});

/// Unbilled time and approved expenses a client could be billed for
/// (mockup 07 A).
typedef ToBill = ({
  List<HourEntryRecord> entries,
  List<ReimbursableExpenseRecord> expenses,
});

final toBillProvider = FutureProvider.family<ToBill, int>((
  ref,
  clientId,
) async {
  ref.watch(ledgerChangesProvider);
  final repo = ref.watch(consultingBillingRepositoryProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final entries = await repo.entries(from: CalendarDate(2000, 1, 1), to: today);
  final expenses = <ReimbursableExpenseRecord>[];
  for (final x in await repo.expenses(clientId: clientId)) {
    if (x.status != 'approved' || !x.eligible || x.reimbursedMinor == null) {
      continue;
    }
    if (await repo.expenseInvoice(x.id) == null) expenses.add(x);
  }
  return (
    entries: [
      for (final h in entries)
        if (h.clientId == clientId &&
            h.billable &&
            h.invoiceId == null &&
            h.timerStartedAt == null &&
            h.minutes > 0)
          h,
    ],
    expenses: expenses,
  );
});

/// Client actions: KRA PIN, picked drafts and merges.
class ClientActions {
  ClientActions(this._ref);
  final Ref _ref;

  ConsultingClientsRepository get _clients =>
      _ref.read(consultingClientsRepositoryProvider);
  DateTime get _now => _ref.read(clockProvider)();

  void _done() {
    _ref.invalidate(clientWorkspaceProvider);
    _ref.invalidate(consultingClientsProvider);
    _ref.invalidate(invoiceRowsProvider);
    _ref.invalidate(toBillProvider);
  }

  /// "Not the same" (mockup 05), kept so the pair is not suggested again.
  Future<void> keepApart(int a, int b) async {
    await _clients.keepApart(a, b, _now);
    _done();
  }

  Future<void> setKraPin(int clientId, String? pin) async {
    await _clients.setKraPin(clientId, pin);
    _done();
  }

  /// A draft of exactly what was picked, with no number yet.
  Future<int> draftOf(
    int clientId, {
    required List<HourEntryRecord> entries,
    required List<ReimbursableExpenseRecord> expenses,
  }) async {
    final days = [
      for (final h in entries) CalendarDate.local(h.day),
      for (final x in expenses) dayOf(x.spentOn),
    ]..sort();
    final ids = [for (final h in entries) h.id, for (final x in expenses) -x.id]
      ..sort();
    final id = await _ref
        .read(consultingBillingRepositoryProvider)
        .draftForPeriod(
          clientId: clientId,
          from: days.first,
          to: days.last,
          requestId: 'picked-$clientId-${ids.join('.')}',
          at: _now,
          reference: 'KES',
          onlyEntries: {for (final h in entries) h.id},
          onlyExpenses: {for (final x in expenses) x.id},
        );
    _done();
    return id;
  }

  Future<int> merge({required int keptId, required int mergedId}) async {
    final id = await _clients.merge(
      keptId: keptId,
      mergedId: mergedId,
      at: _now,
    );
    _done();
    return id;
  }

  Future<void> undoMerge(int mergeId) async {
    await _clients.undo(mergeId, at: _now);
    _done();
  }
}

final clientActionsProvider = Provider<ClientActions>(ClientActions.new);

/// Merges still undoable, newest first.
final undoableMergesProvider = FutureProvider<List<ClientMergeRecord>>((
  ref,
) async {
  ref.watch(ledgerChangesProvider);
  final now = ref.watch(clockProvider)();
  return [
    for (final m
        in await ref.watch(consultingClientsRepositoryProvider).merges())
      if (ConsultingClientsRepository.undoable(m, now)) m,
  ];
});

/// What merging a client would move (mockup 05 B).
final mergeImpactProvider = FutureProvider.family<MergeImpact, int>(
  (ref, mergedId) =>
      ref.watch(consultingClientsRepositoryProvider).impact(mergedId),
);

/// Plans a monthly retainer for engagement [id] (mockup 06 C).
Future<void> planRetainer(
  WidgetRef ref,
  int id, {
  required YearMonth from,
  required int months,
  required int amountMinor,
  required String currency,
}) async {
  await ref
      .read(retainerSchedulesRepositoryProvider)
      .plan(
        id,
        from: from,
        months: months,
        amountMinor: amountMinor,
        currency: currency,
      );
  ref.invalidate(engagementProvider(id));
}

/// A client's engagements (projects), newest first, for the time entry
/// picker (mockup 11 A).
final clientEngagementsProvider =
    FutureProvider.family<List<EngagementRecord>, int>((ref, clientId) {
      ref.watch(ledgerChangesProvider);
      return ref
          .watch(consultingClientsRepositoryProvider)
          .engagementsOf(clientId);
    });

/// An engagement's projects (schema 87), for the time entry picker; a
/// null rate means the engagement's.
final engagementProjectsProvider =
    FutureProvider.family<List<({int id, String name, int? rateMinor})>, int>((
      ref,
      engagementId,
    ) async {
      ref.watch(ledgerChangesProvider);
      return [
        for (final p
            in await ref
                .watch(consultingClientsRepositoryProvider)
                .projectsOf(engagementId))
          (id: p.id, name: p.name, rateMinor: p.rateMinor),
      ];
    });

/// A drafted invoice that can be linked to a retainer month (mockup 21 B).
typedef LinkableDraft = ({InvoiceRowView invoice, bool amountDiffers});

/// Drafts of [engagementId]'s client in its currency that no month links
/// yet, for the month of [period]'s amount.
final linkableDraftsProvider =
    FutureProvider.family<
      List<LinkableDraft>,
      ({int engagementId, String period})
    >((ref, key) async {
      final v = await ref.watch(engagementProvider(key.engagementId).future);
      final month = v.retainer.firstWhere((m) => m.period == key.period);
      final linked = await ref
          .watch(retainerSchedulesRepositoryProvider)
          .linkedInvoiceIds();
      final rows = await ref.watch(
        invoiceRowsProvider(v.engagement.clientId).future,
      );
      return [
        for (final r in rows)
          if (r.number == null &&
              r.currency == v.engagement.currency &&
              !linked.contains(r.id))
            (invoice: r, amountDiffers: r.totalMinor != month.amountMinor),
      ];
    });

/// Links [invoiceId], a draft, to [period]'s month (mockup 21). Linking
/// does not issue, change or number the invoice.
Future<void> linkRetainerInvoice(
  WidgetRef ref,
  int engagementId,
  String period,
  int invoiceId,
) async {
  final repo = ref.read(retainerSchedulesRepositoryProvider);
  if ((await repo.linkedInvoiceIds()).contains(invoiceId)) {
    throw StateError('That invoice is linked to another month');
  }
  await repo.linkInvoice(engagementId, period, invoiceId);
  ref.invalidate(engagementProvider(engagementId));
  ref.invalidate(linkableDraftsProvider);
}

/// Unlinks [period]'s month while its invoice is a draft.
Future<bool> unlinkRetainerInvoice(
  WidgetRef ref,
  int engagementId,
  String period,
) async {
  final done = await ref
      .read(retainerSchedulesRepositoryProvider)
      .unlinkDraft(engagementId, period);
  ref.invalidate(engagementProvider(engagementId));
  ref.invalidate(linkableDraftsProvider);
  return done;
}

/// How an engagement bills (mockup 20 B), as `billing_rates.unit` keeps it.
enum BillingBasis {
  day('Day rate'),
  hour('Hourly'),
  retainer('Retainer'),
  fixed('Fixed');

  const BillingBasis(this.label);
  final String label;
}

/// A monthly retainer to plan with a new engagement (mockup 20 C).
typedef RetainerPlan = ({YearMonth from, int months, int amountMinor});

/// Creates an engagement for [clientId] with its rate, and plans its
/// retainer when one is given (mockup 20). Returns its id.
Future<int> createEngagement(
  WidgetRef ref, {
  required int clientId,
  required String name,
  required String currency,
  required int quoteMinor,
  required int dueDays,
  required BillingBasis basis,
  required int rateMinor,
  required CalendarDate rateFrom,
  int? withholdingRate,
  int? retention,
  int minutesPerDay = 480,
  RetainerPlan? retainer,
  List<({String name, int? rateMinor})> projects = const [],
}) async {
  final id = await ref
      .read(consultingClientsRepositoryProvider)
      .createEngagement(
        clientId: clientId,
        name: name,
        currency: currency,
        quoteMinor: quoteMinor,
        dueDays: dueDays,
        unit: basis.name,
        rateMinor: rateMinor,
        effectiveFromKey:
            rateFrom.year * 10000 + rateFrom.month * 100 + rateFrom.day,
        at: ref.read(clockProvider)(),
        withholdingRate: withholdingRate,
        retention: retention,
        minutesPerDay: minutesPerDay,
        projects: projects,
      );
  if (retainer != null) {
    await ref
        .read(retainerSchedulesRepositoryProvider)
        .plan(
          id,
          from: retainer.from,
          months: retainer.months,
          amountMinor: retainer.amountMinor,
          currency: currency,
        );
  }
  ref.invalidate(clientWorkspaceProvider);
  ref.invalidate(clientEngagementsProvider);
  return id;
}

/// One row of the Clients tab (mockup 03 A).
class ClientListItem {
  const ClientListItem({
    required this.client,
    required this.engagements,
    required this.due,
    required this.overdue,
    this.unbilledMinutes = 0,
  });

  final ClientRow client;
  final int engagements;

  /// What the client owes, per currency; never summed across currencies.
  final Map<String, int> due;
  final bool overdue;

  /// Billable time logged and not yet on an invoice, as on the workspace.
  final int unbilledMinutes;
}

/// The Clients tab's rows: clients in use, or archived ones when the
/// family argument is true.
final clientListProvider = FutureProvider.family<List<ClientListItem>, bool>((
  ref,
  archived,
) async {
  ref.watch(ledgerChangesProvider);
  final clients = ref.watch(consultingClientsRepositoryProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final unbilled = <int, int>{};
  for (final h
      in await ref
          .watch(consultingBillingRepositoryProvider)
          .entries(from: CalendarDate(2000, 1, 1), to: today)) {
    final client = h.clientId;
    if (client == null || h.timerStartedAt != null) continue;
    if (!h.billable || h.invoiceId != null) continue;
    unbilled[client] = (unbilled[client] ?? 0) + h.minutes;
  }
  final items = <ClientListItem>[];
  for (final c in await clients.allClients(archived: archived)) {
    final rows = await ref.watch(invoiceRowsProvider(c.id).future);
    final due = <String, int>{};
    var overdue = false;
    for (final r in rows) {
      if (r.number == null || r.outstandingMinor <= 0) continue;
      if (r.status == InvoiceStatus.forfeited) continue;
      due[r.currency] = (due[r.currency] ?? 0) + r.outstandingMinor;
      if (r.status == InvoiceStatus.overdue) overdue = true;
    }
    items.add(
      ClientListItem(
        client: c,
        engagements: (await clients.engagementsOf(c.id)).length,
        due: due,
        overdue: overdue,
        unbilledMinutes: unbilled[c.id] ?? 0,
      ),
    );
  }
  return items;
});

/// Saves a new client, or [id]'s edits, then refreshes the lists.
Future<int> saveClient(WidgetRef ref, ClientDetails details, {int? id}) async {
  final repo = ref.read(consultingClientsRepositoryProvider);
  final int saved;
  if (id == null) {
    saved = await repo.createClient(details, at: ref.read(clockProvider)());
  } else {
    await repo.updateClient(id, details);
    saved = id;
  }
  _refreshClients(ref);
  return saved;
}

/// Archives [id], or restores it when [restore].
Future<void> archiveClient(
  WidgetRef ref,
  int id, {
  bool restore = false,
}) async {
  final repo = ref.read(consultingClientsRepositoryProvider);
  if (restore) {
    await repo.restore(id);
  } else {
    await repo.archive(id, at: ref.read(clockProvider)());
  }
  _refreshClients(ref);
}

void _refreshClients(WidgetRef ref) {
  ref
    ..invalidate(clientListProvider)
    ..invalidate(consultingClientsProvider)
    ..invalidate(clientWorkspaceProvider);
}
