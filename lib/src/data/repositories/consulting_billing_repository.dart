import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/money.dart';
import '../../domain/consulting/billing/billing.dart';
import '../../domain/consulting/billing/books_posting.dart';
import '../../domain/consulting/billing/fx_choice.dart';
import '../../domain/consulting/billing/fx_choice.dart' as fx;
import '../../domain/consulting/billing/invoice_package.dart';
import '../../domain/consulting/billing/invoice_status.dart';
import '../../domain/consulting/billing/ledger.dart';
import '../../domain/consulting/billing/legacy_report.dart';
import '../../domain/money/amount_checks.dart';
import '../../domain/time/calendar.dart';
import '../../domain/time/calendar_colour.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'transaction_claims.dart';

/// A calendar day as kept in the billing tables: `yyyymmdd`.
int dayKey(CalendarDate d) => d.year * 10000 + d.month * 100 + d.day;

CalendarDate dayOf(int key) =>
    CalendarDate(key ~/ 10000, key ~/ 100 % 100, key % 100);

/// Withholding on a consulting invoice and its certificate number.
typedef WhtCertificateRow = ({
  int id,
  int invoiceId,
  String number,
  String client,
  int amountMinor,
  String currency,
  CalendarDate on,
  String? certificate,
});

/// The currency invoices are referenced in: the space's base currency
/// (configurable; never assumed). Owner default 4 labels it "reference"
/// on the client's PDF. No billing or receiving currency is assumed.
String get referenceCurrency => BaseCurrency.code;

/// Consulting billing on the tables of doc 15 §F: clients, rates, time,
/// expenses, drafts, atomic issuance, allocations, write-offs and eTIMS
/// documents. Status is always derived from these rows (doc 16 §9).
class ConsultingBillingRepository {
  ConsultingBillingRepository(this._db);

  final AppDatabase _db;

  Future<int> addClient({
    required String name,
    required DateTime at,
    String? kraPin,
    String? defaultCurrency,
    int? defaultDueDays,
    int graceDays = 0,
  }) async => _db
      .into(_db.clients)
      .insert(
        ClientsCompanion.insert(
          name: notBlank(name, 'name'),
          kraPin: Value(kraPin?.trim().toUpperCase()),
          defaultCurrency: Value(
            defaultCurrency == null
                ? null
                : currencyCode(defaultCurrency, 'defaultCurrency'),
          ),
          defaultDueDays: Value(notNegativeOrNull(defaultDueDays, 'dueDays')),
          graceDays: Value(notNegative(graceDays, 'graceDays')),
          createdAt: at,
        ),
      );

  Future<ClientRecord> client(int id) =>
      (_db.select(_db.clients)..where((c) => c.id.equals(id))).getSingle();

  /// Adds a day rate from [effectiveFrom]. Rates are never edited in place
  /// once used; a change is a new rate.
  Future<int> addDayRate({
    required int clientId,
    required int amountMinor,
    required String currency,
    required CalendarDate effectiveFrom,
    required DateTime at,
    int? contractId,
    int minutesPerDay = 480,
  }) async => _db
      .into(_db.billingRates)
      .insert(
        BillingRatesCompanion.insert(
          clientId: Value(clientId),
          contractId: Value(contractId),
          unit: 'day',
          amountMinor: positive(amountMinor, 'amountMinor'),
          currency: currencyCode(currency, 'currency'),
          minutesPerDay: Value(positive(minutesPerDay, 'minutesPerDay')),
          effectiveFrom: dayKey(effectiveFrom),
          createdAt: at,
        ),
      );

  Future<RateSchedule> _schedule(int clientId) async => RateSchedule([
    for (final r in await (_db.select(
      _db.billingRates,
    )..where((r) => r.clientId.equals(clientId) & r.unit.equals('day'))).get())
      DayRate(
        amountMinor: r.amountMinor,
        currency: r.currency,
        effectiveFrom: dayOf(r.effectiveFrom),
        minutesPerDay: r.minutesPerDay,
      ),
  ]);

  /// Logs [minutes] of [task] on [date], with a snapshot of the rate in
  /// force that day (StateError when none is).
  Future<int> logTime({
    required int clientId,
    required CalendarDate date,
    required int minutes,
    required String task,
    required DateTime at,
    bool billable = true,
    int? contractId,
    int? engagementId,
    int? engagementProjectId,
    DateTime? startedAt,
    DateTime? endedAt,
  }) {
    if (minutes <= 0) throw ArgumentError.value(minutes, 'minutes');
    checkWorkTimes(startedAt, endedAt);
    return _entry(
      startedAt: startedAt,
      endedAt: endedAt,
      clientId: clientId,
      date: date,
      minutes: minutes,
      task: task,
      at: at,
      billable: billable,
      contractId: contractId,
      engagementId: engagementId,
      engagementProjectId: engagementProjectId,
    );
  }

  /// The rate an entry on engagement project [projectId] on [date] is
  /// priced with (schema 87): the project's own rate when it has one,
  /// otherwise the engagement's rate in force that day, in the
  /// engagement's currency and unit. An hourly rate is kept as a rate for
  /// 60 minutes, so pricing reads it the same way as a day rate.
  Future<({DayRate rate, String unit, int? rateId, int engagementId})>
  projectRateOn(int projectId, CalendarDate date) async {
    final p = await (_db.select(
      _db.engagementProjects,
    )..where((r) => r.id.equals(projectId))).getSingle();
    final e = await (_db.select(
      _db.engagements,
    )..where((r) => r.id.equals(p.engagementId))).getSingle();
    final base =
        await (_db.select(_db.billingRates)
              ..where(
                (r) =>
                    r.engagementId.equals(e.id) &
                    r.unit.isIn(const ['day', 'hour']) &
                    r.effectiveFrom.isSmallerOrEqualValue(dayKey(date)),
              )
              ..orderBy([
                (r) => OrderingTerm.desc(r.effectiveFrom),
                (r) => OrderingTerm.desc(r.id),
              ])
              ..limit(1))
            .getSingleOrNull();
    if (base == null) {
      throw StateError('No day or hourly rate for engagement ${e.id}');
    }
    final hourly = base.unit == 'hour';
    return (
      rate: DayRate(
        amountMinor: p.rateMinor ?? base.amountMinor,
        currency: base.currency,
        effectiveFrom: dayOf(base.effectiveFrom),
        minutesPerDay: hourly ? 60 : base.minutesPerDay,
      ),
      unit: base.unit,
      rateId: p.rateMinor == null ? base.id : null,
      engagementId: e.id,
    );
  }

  Future<int> _entry({
    required int clientId,
    required CalendarDate date,
    required int minutes,
    required String task,
    required DateTime at,
    bool billable = true,
    int? contractId,
    int? engagementId,
    int? engagementProjectId,
    DateTime? timerStartedAt,
    DateTime? startedAt,
    DateTime? endedAt,
  }) => _db.transaction(() async {
    final client = await this.client(clientId);
    if (engagementProjectId != null) {
      final r = await projectRateOn(engagementProjectId, date);
      if (engagementId != null && engagementId != r.engagementId) {
        throw ArgumentError.value(engagementId, 'engagementId');
      }
      return _db
          .into(_db.hourEntries)
          .insert(
            HourEntriesCompanion.insert(
              client: client.name,
              what: task,
              task: Value(task),
              day: date.startInstant,
              minutes: minutes,
              billable: Value(billable),
              clientId: Value(clientId),
              contractId: Value(contractId),
              engagementId: Value(r.engagementId),
              engagementProjectId: Value(engagementProjectId),
              rateId: Value(r.rateId),
              rateSnapshotMinor: Value(r.rate.amountMinor),
              rateCurrency: Value(r.rate.currency),
              rateUnit: Value(r.unit),
              minutesPerDaySnapshot: Value(r.rate.minutesPerDay),
              timerStartedAt: Value(timerStartedAt),
              startedAt: Value(startedAt),
              endedAt: Value(endedAt),
              createdAt: at,
            ),
          );
    }
    final rate = (await _schedule(clientId)).rateOn(date);
    final rateRow =
        await (_db.select(_db.billingRates)..where(
              (r) =>
                  r.clientId.equals(clientId) &
                  r.unit.equals('day') &
                  r.effectiveFrom.equals(dayKey(rate.effectiveFrom)),
            ))
            .get();
    return _db
        .into(_db.hourEntries)
        .insert(
          HourEntriesCompanion.insert(
            client: client.name,
            what: task,
            task: Value(task),
            day: date.startInstant,
            minutes: minutes,
            billable: Value(billable),
            clientId: Value(clientId),
            contractId: Value(contractId),
            engagementId: Value(engagementId),
            rateId: Value(rateRow.lastOrNull?.id),
            rateSnapshotMinor: Value(rate.amountMinor),
            rateCurrency: Value(rate.currency),
            rateUnit: const Value('day'),
            minutesPerDaySnapshot: Value(rate.minutesPerDay),
            timerStartedAt: Value(timerStartedAt),
            startedAt: Value(startedAt),
            endedAt: Value(endedAt),
            createdAt: at,
          ),
        );
  });

  /// A supplier cost the client will reimburse, kept in its own currency.
  Future<int> addExpense({
    required int clientId,
    required String supplier,
    required CalendarDate spentOn,
    required int amountMinor,
    required String currency,
    required DateTime at,
    int? receiptDocumentId,
    int taxMinor = 0,
    bool paid = true,
    bool eligible = true,
    String? note,
  }) async => _db
      .into(_db.reimbursableExpenses)
      .insert(
        ReimbursableExpensesCompanion.insert(
          clientId: Value(clientId),
          supplier: notBlank(supplier, 'supplier'),
          spentOn: dayKey(spentOn),
          amountMinor: positive(amountMinor, 'amountMinor'),
          currency: currencyCode(currency, 'currency'),
          receiptDocumentId: Value(receiptDocumentId),
          taxMinor: Value(_taxWithin(taxMinor, amountMinor)),
          paymentStatus: Value(paid ? 'paid' : 'unpaid'),
          eligible: Value(eligible),
          note: Value(note),
          createdAt: at,
        ),
      );

  /// Approves an expense for [amountMinor] in [currency], as supplied by
  /// the person (owner default 2); never converted by the app.
  Future<void> approveExpense(
    int id, {
    required int amountMinor,
    required String currency,
  }) async =>
      (_db.update(
        _db.reimbursableExpenses,
      )..where((e) => e.id.equals(id))).write(
        ReimbursableExpensesCompanion(
          status: const Value('approved'),
          reimbursedMinor: Value(positive(amountMinor, 'amountMinor')),
          reimbursedCurrency: Value(currencyCode(currency, 'currency')),
          reimbursedSource: Value(AmountSource.supplied.name),
        ),
      );

  /// Sets how [id] is recovered (doc 18 §8): `on_behalf` (a disbursement,
  /// never revenue) or `principal` (charged on as income). Refused once
  /// the expense is on an issued invoice: its Books treatment is fixed
  /// then, and history is not rewritten.
  Future<void> setExpenseBasis(int id, String basis) => _db.transaction(
    () async {
      if (!const {'on_behalf', 'principal'}.contains(basis)) {
        throw ArgumentError.value(basis, 'basis');
      }
      final invoiceId = await expenseInvoice(id);
      if (invoiceId != null && (await _invoice(invoiceId)).status != 'draft') {
        throw StateError('Expense $id is on an issued invoice');
      }
      await (_db.update(_db.reimbursableExpenses)
            ..where((e) => e.id.equals(id)))
          .write(ReimbursableExpensesCompanion(basis: Value(basis)));
    },
  );

  /// Links reimbursable expense [id] to the bank or M-Pesa payment to its
  /// supplier [transactionId] (doc 18 §8): money out, in the expense's
  /// currency, at least the expense's amount, and paying no other
  /// expense. On the on-behalf basis the payment's spending is then
  /// replaced by Recoverable from clients in the Books.
  Future<void> linkExpensePayment(int id, {required int transactionId}) =>
      _db.transaction(() async {
        final e = await expense(id);
        final t = await (_db.select(
          _db.transactions,
        )..where((r) => r.id.equals(transactionId))).getSingleOrNull();
        if (t == null) throw StateError('No such transaction');
        if (t.direction != TransactionDirection.outflow) {
          throw StateError('The supplier payment must be money out');
        }
        if (t.currency != e.currency) {
          throw StateError(
            'The payment is in ${t.currency}; the expense in ${e.currency}',
          );
        }
        final others =
            await (_db.select(_db.reimbursableExpenses)..where(
                  (x) =>
                      x.transactionId.equals(transactionId) &
                      x.id.equals(id).not(),
                ))
                .get();
        final taken = others.fold(0, (s, x) => s + x.amountMinor);
        if (taken + e.amountMinor > t.amountMinor) {
          throw AllocationExceedsTransaction(
            transactionId,
            t.amountMinor,
            taken + e.amountMinor,
          );
        }
        await (_db.update(
          _db.reimbursableExpenses,
        )..where((x) => x.id.equals(id))).write(
          ReimbursableExpensesCompanion(transactionId: Value(transactionId)),
        );
      });

  /// Takes the supplier payment off reimbursable expense [id], so the
  /// payment can be deleted (D-16). The expense itself is kept.
  Future<void> unlinkExpensePayment(int id) =>
      (_db.update(
        _db.reimbursableExpenses,
      )..where((x) => x.id.equals(id))).write(
        const ReimbursableExpensesCompanion(transactionId: Value(null)),
      );

  /// Keeps [choice] as a rate snapshot for [purpose]; [confirmed] when
  /// the person approved it.
  Future<int> _snapshot(
    RateChoice choice,
    RatePurpose purpose, {
    required DateTime at,
    bool confirmed = true,
  }) => _db
      .into(_db.fxSnapshots)
      .insert(
        FxSnapshotsCompanion.insert(
          fromCurrency: choice.from,
          toCurrency: choice.to,
          rateMicros: checkRateMicros(choice.rateMicros),
          onDay: dayKey(choice.effectiveFrom),
          source: choice.source.name,
          purpose: Value(purpose.name),
          enteredRate: Value(choice.enteredText),
          enteredInverse: Value(choice.enteredInverse),
          inverseRateMicros: Value(choice.inverseMicros),
          confirmedAt: Value(confirmed ? at : null),
          createdAt: at,
        ),
      );

  /// A preferred rate for a client, or one of its engagements, from
  /// [effectiveFrom]. Added, never edited; issued invoices keep theirs.
  Future<int> addPreferredRate({
    required int clientId,
    required String from,
    required String to,
    required int rateMicros,
    required CalendarDate effectiveFrom,
    required DateTime at,
    int? engagementId,
  }) async {
    checkCurrencyPair(from, to);
    return _db
        .into(_db.preferredFxRates)
        .insert(
          PreferredFxRatesCompanion.insert(
            clientId: Value(clientId),
            engagementId: Value(engagementId),
            fromCurrency: from,
            toCurrency: to,
            rateMicros: checkRateMicros(rateMicros),
            effectiveFrom: dayKey(effectiveFrom),
            createdAt: at,
          ),
        );
  }

  /// The suggested rate for draft [invoiceId] on [on]: engagement, then
  /// client, then the last confirmed for the pair; null for manual entry.
  /// [online] is passed only when the person asked for one. Offline.
  Future<RateChoice?> suggestedRate(
    int invoiceId, {
    required CalendarDate on,
    int? engagementId,
    RateChoice? online,
  }) async => (await rateOptions(
    invoiceId,
    on: on,
    engagementId: engagementId,
    online: online,
  )).suggested;

  /// Every rate on offer for draft [invoiceId]'s fees on [on], apart:
  /// engagement, client and last used, all from the phone (offline).
  /// [online] is passed only when the person asked for one.
  Future<RateOptions> rateOptions(
    int invoiceId, {
    required CalendarDate on,
    int? engagementId,
    RateChoice? online,
  }) async {
    final inv = await _invoice(invoiceId);
    final to = inv.referenceCurrency ?? referenceCurrency;
    final last =
        await (_db.select(_db.fxSnapshots)
              ..where(
                (f) =>
                    f.fromCurrency.equals(inv.currency) &
                    f.toCurrency.equals(to) &
                    f.purpose.equals(RatePurpose.fees.name) &
                    f.confirmedAt.isNotNull(),
              )
              ..orderBy([(f) => OrderingTerm.desc(f.id)])
              ..limit(1))
            .getSingleOrNull();
    return fx.rateOptions(
      from: inv.currency,
      to: to,
      on: on,
      clientId: inv.clientId,
      engagementId: engagementId,
      preferred: [
        for (final p in await (_db.select(
          _db.preferredFxRates,
        )..where((p) => p.clientId.equalsNullable(inv.clientId))).get())
          PreferredRate(
            from: p.fromCurrency,
            to: p.toCurrency,
            rateMicros: p.rateMicros,
            effectiveFrom: dayOf(p.effectiveFrom),
            clientId: p.clientId,
            engagementId: p.engagementId,
          ),
      ],
      lastUsed: last == null
          ? null
          : RateChoice(
              from: last.fromCurrency,
              to: last.toCurrency,
              rateMicros: last.rateMicros,
              source: RateSource.previous,
              effectiveFrom: dayOf(last.onDay),
              // Typed the other way round, it stays exact when used again.
              enteredInverse: last.inverseRateMicros != null,
              typedRateMicros: last.inverseRateMicros,
            ),
      online: online,
    );
  }

  /// Confirms the rate(s) of draft [invoiceId]: [fees], and
  /// [reimbursement] when it differs (else the fees rate). Required
  /// before issue; refused once issued.
  Future<void> confirmRates(
    int invoiceId, {
    required RateChoice fees,
    required DateTime at,
    RateChoice? reimbursement,
  }) => _db.transaction(() async {
    final inv = await _invoice(invoiceId);
    if (inv.status != 'draft') throw StateError('Rates are frozen at issue');
    final to = inv.referenceCurrency ?? referenceCurrency;
    for (final c in [fees, ?reimbursement]) {
      if (c.from != inv.currency || c.to != to) {
        throw ArgumentError('Rate is not ${inv.currency}/$to');
      }
    }
    final feesId = await _snapshot(fees, RatePurpose.fees, at: at);
    final reimbursementId = reimbursement == null
        ? feesId
        : await _snapshot(reimbursement, RatePurpose.reimbursement, at: at);
    await (_db.update(
      _db.invoices,
    )..where((i) => i.id.equals(invoiceId))).write(
      InvoicesCompanion(
        fxSnapshotId: Value(feesId),
        reimbursementFxSnapshotId: Value(reimbursementId),
        fxRateMicros: Value(fees.rateMicros),
        fxSource: Value(fees.source.name),
        fxDate: Value(dayKey(fees.effectiveFrom)),
      ),
    );
  });

  /// The approved fees rate of [invoiceId]; null before confirmation.
  Future<FxSnapshotRecord?> fxOf(int invoiceId) async {
    final id = (await _invoice(invoiceId)).fxSnapshotId;
    return id == null ? null : _fx(id);
  }

  /// Rate snapshot [id].
  Future<FxSnapshotRecord> fxById(int id) => _fx(id);

  Future<FxSnapshotRecord> _fx(int id) =>
      (_db.select(_db.fxSnapshots)..where((f) => f.id.equals(id))).getSingle();

  /// [minor] of [from] in [to] at [snap]: exactly by the figure typed the
  /// other way round when it was (FX-7).
  static int _at(FxSnapshotRecord snap, int minor, String from, String to) =>
      convertKept(minor, from, to, snap.rateMicros, snap.inverseRateMicros);

  /// Fees, reimbursements and total in the reference currency, each at
  /// its own approved snapshot; originals are kept on the invoice.
  Future<({int fees, int reimbursed, int total})> referenceAmounts(
    int invoiceId,
  ) async {
    final inv = await _invoice(invoiceId);
    final f = inv.fxSnapshotId;
    if (f == null) {
      throw MissingRateError(
        inv.currency,
        inv.referenceCurrency ?? referenceCurrency,
        CalendarDate.local(inv.issuedOn),
      );
    }
    final fx = await _fx(f);
    final rx = await _fx(inv.reimbursementFxSnapshotId ?? f);
    final fees = _at(fx, inv.feesMinor, inv.currency, fx.toCurrency);
    final reimbursed = _at(rx, inv.costsMinor, inv.currency, rx.toCurrency);
    return (fees: fees, reimbursed: reimbursed, total: fees + reimbursed);
  }

  /// Realised FX gain (positive) or loss in the reference currency over
  /// [invoiceId]'s payments with a settlement rate.
  ///
  /// With [asOf], only payments made by the end of that day and not
  /// reversed by then count: later events never change it.
  Future<int> realisedFx(int invoiceId, {CalendarDate? asOf}) async {
    final inv = await _invoice(invoiceId);
    final booked = await referenceAmounts(invoiceId);
    final total = inv.feesMinor + inv.costsMinor;
    bool byThen(InvoicePaymentRecord p) =>
        asOf == null || !CalendarDate.local(p.paidOn).isAfter(asOf);
    final payments = [
      for (final p in await _paymentRows(invoiceId))
        if (byThen(p)) p,
    ];
    final reversed = {
      for (final p in payments)
        if (p.reversesId != null) p.reversesId!,
    };
    var out = 0;
    for (final p in payments) {
      if (p.reversesId != null || reversed.contains(p.id)) continue;
      final s = await _settled(inv, booked.total, total, p);
      out += s?.gainMinor ?? 0;
    }
    return out;
  }

  /// How payment [paymentId] of an invoice settled in another currency
  /// (mockup 18 C), read from what was recorded: null when it landed in
  /// the invoice's own currency. Nothing is stored or recomputed here
  /// beyond what [realisedFx] counts.
  Future<Settlement?> settlementOf(int paymentId) async {
    final p = await (_db.select(
      _db.invoicePayments,
    )..where((r) => r.id.equals(paymentId))).getSingle();
    final inv = await _invoice(p.invoiceId);
    final booked = await referenceAmounts(inv.id);
    return _settled(inv, booked.total, inv.feesMinor + inv.costsMinor, p);
  }

  Future<Settlement?> _settled(
    InvoiceRecord inv,
    int bookedTotal,
    int total,
    InvoicePaymentRecord p,
  ) async {
    // Received in the invoice's own currency: nothing converted, no FX
    // until that balance is converted (see `ForeignHolding`).
    if (p.receivedCurrency == inv.currency) return null;
    final base = inv.referenceCurrency ?? referenceCurrency;
    final settlement = p.fxSnapshotId == null
        ? null
        : await _fx(p.fxSnapshotId!);
    final second = p.statutoryFxSnapshotId == null
        ? null
        : await _fx(p.statutoryFxSnapshotId!);
    int? inBase;
    if (p.receivedCurrency == base) {
      inBase = p.receivedMinor;
    } else if (second != null) {
      inBase = _at(second, p.receivedMinor, second.fromCurrency, base);
    }
    // Against the invoice's commercial rate (owner default 2).
    final atInvoice = mulDivRound(p.appliedMinor, bookedTotal, total);
    return Settlement(
      appliedMinor: p.appliedMinor,
      invoiceCurrency: inv.currency,
      receivedMinor: p.receivedMinor,
      receivedCurrency: p.receivedCurrency,
      baseCurrency: base,
      settlementRate: settlement,
      atInvoiceRateMinor: atInvoice,
      inBaseMinor: inBase,
      statutoryRate: p.receivedCurrency == base ? second : null,
      receivedToBaseRate: p.receivedCurrency == base ? null : second,
    );
  }

  /// A draft invoice for [clientId]'s unbilled billable time from [from]
  /// to [to] and its approved, unbilled expenses ([onlyEntries] and
  /// [onlyExpenses] narrow it to what the person picked, mockup 07). The entries and
  /// expenses are locked to the draft at once, so nothing is billed
  /// twice. Creating again with [requestId] returns the same draft.
  Future<int> draftForPeriod({
    required int clientId,
    required CalendarDate from,
    required CalendarDate to,
    required String requestId,
    required DateTime at,
    String? reference,
    Set<int>? onlyEntries,
    Set<int>? onlyExpenses,
  }) => _db.transaction(() async {
    final existing = await (_db.select(
      _db.invoices,
    )..where((i) => i.requestId.equals(requestId))).getSingleOrNull();
    if (existing != null) return existing.id;
    final client = await this.client(clientId);
    final settled = {
      for (final r in await _db.select(_db.clientReceiptEntries).get())
        r.hourEntryId,
    };
    final rows =
        await (_db.select(_db.hourEntries)
              ..where(
                (h) =>
                    h.clientId.equals(clientId) &
                    h.invoiceId.isNull() &
                    h.billable.equals(true) &
                    h.timerStartedAt.isNull() &
                    h.minutes.isBiggerThanValue(0) &
                    h.day.isBiggerOrEqualValue(from.startInstant) &
                    h.day.isSmallerThanValue(to.addDays(1).startInstant),
              )
              ..orderBy([(h) => OrderingTerm.asc(h.day)]))
            .get();
    final entries = [
      for (final h in rows)
        if (!settled.contains(h.id) &&
            (onlyEntries == null || onlyEntries.contains(h.id)))
          h,
    ];
    final fees = feeLinesFromSnapshots([
      for (final h in entries)
        (
          TimeEntry(
            id: h.id,
            date: CalendarDate.local(h.day),
            minutes: h.minutes,
            task: h.task ?? h.what,
          ),
          _snapshotOf(h),
        ),
    ]);
    final expenses =
        await (_db.select(_db.reimbursableExpenses)..where(
              (e) =>
                  e.clientId.equals(clientId) &
                  e.status.equals('approved') &
                  e.eligible.equals(true),
            ))
            .get();
    final allocated = {
      for (final a in await _db.select(_db.expenseAllocations).get())
        a.expenseId,
    };
    final open = [
      for (final e in expenses)
        if (!allocated.contains(e.id) &&
            e.reimbursedMinor != null &&
            (onlyExpenses == null || onlyExpenses.contains(e.id)))
          e,
    ];
    final currencies = {
      for (final f in fees) f.currency,
      for (final e in open) e.reimbursedCurrency!,
    };
    if (currencies.length > 1) {
      throw StateError('One invoice has one currency, got $currencies');
    }
    final currency =
        currencies.firstOrNull ??
        client.defaultCurrency ??
        reference ??
        referenceCurrency;
    final feesMinor = fees.fold(0, (s, f) => s + f.amountMinor);
    final costsMinor = open.fold(0, (s, e) => s + e.reimbursedMinor!);
    final id = await _db
        .into(_db.invoices)
        .insert(
          InvoicesCompanion.insert(
            number: 'Draft',
            client: client.name,
            clientId: Value(clientId),
            issuedOn: to.startInstant,
            billBy: 'hours',
            hoursDetail: 'day',
            timesheet: const Value(true),
            withholding: 'none',
            feesMinor: feesMinor,
            feesShownMinor: feesMinor,
            costsMinor: Value(costsMinor),
            currency: Value(currency),
            status: const Value('draft'),
            requestId: Value(requestId),
            serviceFrom: Value(dayKey(from)),
            serviceTo: Value(dayKey(to)),
            referenceCurrency: Value(reference ?? referenceCurrency),
            createdAt: at,
          ),
        );
    for (final f in fees) {
      await _db
          .into(_db.invoiceLines)
          .insert(
            InvoiceLinesCompanion.insert(
              invoiceId: id,
              kind: 'fees',
              name: 'Professional fees',
              detail: Value('${f.days} days'),
              amountMinor: f.amountMinor,
              minutes: Value(f.minutes),
              minutesPerDay: Value(f.rate.minutesPerDay),
              rateMinor: Value(f.rate.amountMinor),
              rateCurrency: Value(f.rate.currency),
            ),
          );
      await (_db.update(_db.hourEntries)..where((h) => h.id.isIn(f.entryIds)))
          .write(HourEntriesCompanion(invoiceId: Value(id)));
    }
    if (open.isNotEmpty) {
      final line = await _db
          .into(_db.invoiceLines)
          .insert(
            InvoiceLinesCompanion.insert(
              invoiceId: id,
              kind: 'cost',
              name: 'Reimbursable expenses',
              amountMinor: costsMinor,
            ),
          );
      for (final e in open) {
        await _db
            .into(_db.expenseAllocations)
            .insert(
              ExpenseAllocationsCompanion.insert(
                expenseId: Value(e.id),
                invoiceLineId: line,
                amountMinor: e.reimbursedMinor!,
              ),
            );
      }
    }
    return id;
  });

  DayRate _snapshotOf(HourEntryRecord h) {
    final amount = h.rateSnapshotMinor;
    final currency = h.rateCurrency;
    if (amount == null || currency == null) {
      throw StateError('Entry ${h.id} has no rate snapshot');
    }
    return DayRate(
      amountMinor: amount,
      currency: currency,
      effectiveFrom: CalendarDate(1970, 1, 1),
      minutesPerDay: h.minutesPerDaySnapshot ?? 480,
    );
  }

  /// Issues draft [invoiceId] on [on], atomically: the year's next series
  /// number (`INV-2026-047`), due date, and the reference-currency rate
  /// snapshot (a missing rate is a [MissingRateError], never substituted).
  /// Issuing an issued invoice again returns it unchanged.
  /// The number issuing on [on] would give next; nothing is reserved.
  Future<String> nextNumber(CalendarDate on) async {
    final series = await (_db.select(
      _db.invoiceSeries,
    )..where((s) => s.year.equals(on.year))).getSingleOrNull();
    return seriesNumber(on.year, series?.nextNumber ?? 1);
  }

  Future<InvoiceRecord> issue(
    int invoiceId, {
    required CalendarDate on,
    int dueDays = 15,
  }) => _db.transaction(() async {
    final inv = await _invoice(invoiceId);
    if (inv.status == 'issued') return inv;
    if (inv.status != 'draft') throw StateError('Invoice ${inv.status}');
    FxSnapshotRecord? fx;
    final reference = inv.referenceCurrency;
    if (reference != null && reference != inv.currency) {
      final id = inv.fxSnapshotId;
      fx = id == null ? null : await _fx(id);
      // No confirmed rate: a missing rate, never substituted.
      if (fx == null || fx.confirmedAt == null) {
        throw MissingRateError(inv.currency, reference, on);
      }
    }
    final year = on.year;
    await _db.customStatement(
      'INSERT OR IGNORE INTO invoice_series (year, next_number) VALUES (?, 1)',
      [year],
    );
    final series = await (_db.select(
      _db.invoiceSeries,
    )..where((s) => s.year.equals(year))).getSingle();
    final n = series.nextNumber;
    await (_db.update(_db.invoiceSeries)..where((s) => s.year.equals(year)))
        .write(InvoiceSeriesCompanion(nextNumber: Value(n + 1)));
    await (_db.update(
      _db.invoices,
    )..where((i) => i.id.equals(invoiceId))).write(
      InvoicesCompanion(
        number: Value(seriesNumber(year, n)),
        seriesYear: Value(year),
        seriesNumber: Value(n),
        status: const Value('issued'),
        issuedOn: Value(on.startInstant),
        dueOn: Value(on.addDays(dueDays).startInstant),
        fxSnapshotId: Value(fx?.id),
        // Policy 1: recognised at the consultant-approved commercial rate
        // unless a separate accounting rate is confirmed; fixed from here.
        accountingFxSnapshotId: Value(inv.accountingFxSnapshotId ?? fx?.id),
        fxRateMicros: Value(fx?.rateMicros),
        fxSource: Value(fx?.source),
        fxDate: Value(fx?.onDay),
      ),
    );
    return _invoice(invoiceId);
  });

  static String seriesNumber(int year, int n) =>
      'INV-$year-${n.toString().padLeft(3, '0')}';

  Future<List<InvoicePaymentRecord>> _paymentRows(int invoiceId) => (_db.select(
    _db.invoicePayments,
  )..where((p) => p.invoiceId.equals(invoiceId))).get();

  Future<List<InvoiceWriteOffRecord>> _writeOffRows(int invoiceId) =>
      (_db.select(
        _db.invoiceWriteOffs,
      )..where((w) => w.invoiceId.equals(invoiceId))).get();

  /// [taxMinor] when it is within the expense's [amountMinor].
  static int _taxWithin(int taxMinor, int amountMinor) {
    require(
      taxMinor >= 0 && taxMinor <= amountMinor,
      taxMinor,
      'taxMinor',
      'must be between zero and the amount',
    );
    return taxMinor;
  }

  Future<InvoiceRecord> _invoice(int id) =>
      (_db.select(_db.invoices)..where((i) => i.id.equals(id))).getSingle();

  /// Applies [amountMinor] of [kind] to issued invoice [invoiceId] on
  /// [on]. Refused past what is outstanding (an overpayment is a separate
  /// credit).
  Future<int> allocate(
    int invoiceId, {
    required CalendarDate on,
    required int amountMinor,
    required DateTime at,
    AllocationKind kind = AllocationKind.payment,
    int? transactionId,
    RateChoice? statutory,
    RateChoice? receivedToBase,
    int? receivedMinor,
    String? receivedCurrency,
    String? typedSettlementRate,
  }) => _db.transaction(() async {
    final account = await this.account(invoiceId);
    final inv0 = await _invoice(invoiceId);
    // Owner default 1: the amount received is stored; the settlement
    // rate is derived from it, and a typed rate is kept beside it.
    positive(amountMinor, 'amountMinor');
    final received = positive(receivedMinor ?? amountMinor, 'receivedMinor');
    final receivedIn = currencyCode(
      receivedCurrency ?? inv0.currency,
      'receivedCurrency',
    );
    final settlementId = receivedIn == inv0.currency
        ? null
        : await _snapshot(
            RateChoice(
              from: inv0.currency,
              to: receivedIn,
              rateMicros: impliedRateMicros(
                amountMinor,
                inv0.currency,
                received,
                receivedIn,
              ),
              source: RateSource.manual,
              effectiveFrom: on,
              enteredText: typedSettlementRate,
            ),
            RatePurpose.settlement,
            at: at,
          );
    final statutoryId = statutory == null
        ? null
        : await _snapshot(statutory, RatePurpose.statutory, at: at);
    // Received in a third currency: its base-currency value, for realised
    // FX, comes from a rate of its own.
    final base = inv0.referenceCurrency ?? referenceCurrency;
    int? baseId;
    if (receivedIn != inv0.currency && receivedIn != base) {
      if (receivedToBase == null ||
          receivedToBase.from != receivedIn ||
          receivedToBase.to != base) {
        throw MissingRateError(receivedIn, base, on);
      }
      baseId = await _snapshot(receivedToBase, RatePurpose.statutory, at: at);
    }
    account.pay(Allocation(on: on, amountMinor: amountMinor, kind: kind));
    if (transactionId != null) {
      await _checkWithinTransaction(transactionId, received, receivedIn);
    }
    return _db
        .into(_db.invoicePayments)
        .insert(
          InvoicePaymentsCompanion.insert(
            invoiceId: invoiceId,
            transactionId: Value(transactionId),
            paidOn: on.startInstant,
            appliedMinor: amountMinor,
            invoicedMinor: amountMinor,
            arrivedMinor: amountMinor,
            receivedMinor: received,
            receivedCurrency: receivedIn,
            bankRateMicros: 1000000,
            referenceRateMicros: 1000000,
            bankCharge: Value(kind == AllocationKind.bankCharge),
            kind: Value(kind.name),
            fxSnapshotId: Value(settlementId),
            statutoryFxSnapshotId: Value(statutoryId ?? baseId),
            createdAt: at,
          ),
        );
  });

  /// Reverses allocation [paymentId] with a new row and a reason; the
  /// original stays.
  Future<int> reverseAllocation(
    int paymentId, {
    required CalendarDate on,
    required String reason,
    required DateTime at,
  }) => _db.transaction(() async {
    if (reason.trim().isEmpty) throw ArgumentError.value(reason, 'reason');
    final p = await (_db.select(
      _db.invoicePayments,
    )..where((r) => r.id.equals(paymentId))).getSingle();
    final already = await (_db.select(
      _db.invoicePayments,
    )..where((r) => r.reversesId.equals(paymentId))).get();
    if (p.reversesId != null || already.isNotEmpty) {
      throw StateError('Already a reversal or reversed');
    }
    if (dayKey(on) < dayKey(CalendarDate.local(p.paidOn))) {
      throw StateError('A reversal cannot come before its payment');
    }
    return _db
        .into(_db.invoicePayments)
        .insert(
          p
              .toCompanion(false)
              .copyWith(
                id: const Value.absent(),
                paidOn: Value(on.startInstant),
                reversesId: Value(paymentId),
                reason: Value(reason.trim()),
                createdAt: Value(at),
              ),
        );
  });

  /// Reverses every part of one recorded payment (cash, withholding,
  /// charge) on [on] with [reason], all or none. Parts already reversed
  /// are skipped, so a retry is harmless.
  Future<void> reversePayment(
    List<int> paymentIds, {
    required CalendarDate on,
    required String reason,
    required DateTime at,
  }) => _db.transaction(() async {
    for (final id in paymentIds) {
      final done = await (_db.select(
        _db.invoicePayments,
      )..where((r) => r.reversesId.equals(id))).get();
      if (done.isNotEmpty) continue;
      await reverseAllocation(id, on: on, reason: reason, at: at);
    }
  });

  /// Records one payment on [invoiceId] on [on], atomically: the cash
  /// [paidMinor], and any tax the client withheld and bank charge, each
  /// in the invoice currency. For money that landed in another currency,
  /// [receivedMinor] in [receivedCurrency]. All parts are kept, or none.
  Future<void> recordPayment(
    int invoiceId, {
    required CalendarDate on,
    required DateTime at,
    required int paidMinor,
    int withheldMinor = 0,
    int bankChargeMinor = 0,
    int? transactionId,
    int? receivedMinor,
    String? receivedCurrency,
    String? requestId,
    int overpaidMinor = 0,
    String? certificate,
  }) => _db.transaction(() async {
    notNegative(withheldMinor, 'withheldMinor');
    notNegative(overpaidMinor, 'overpaidMinor');
    notNegative(bankChargeMinor, 'bankChargeMinor');
    if (requestId != null &&
        await (_db.select(
              _db.invoicePayments,
            )..where((p) => p.requestId.equals(requestId))).getSingleOrNull() !=
            null) {
      return; // Saved already: a retry or a double tap.
    }
    if (transactionId != null) {
      // Idempotent per transaction: a second save of the same receipt
      // (a double tap, a retry after an error) changes nothing.
      // One receipt may pay several invoices of one client (doc 18 §7.3),
      // within its amount (checked in [allocate]).
      final live = await _livePaymentsOf(transactionId);
      if (live.any((p) => p.invoiceId == invoiceId)) return;
      await _sameClient(transactionId, invoiceId);
    }
    final cash = await allocate(
      invoiceId,
      on: on,
      amountMinor: paidMinor,
      at: at,
      transactionId: transactionId,
      receivedMinor: receivedMinor,
      receivedCurrency: receivedCurrency,
    );
    if (requestId != null) {
      await (_db.update(_db.invoicePayments)..where((p) => p.id.equals(cash)))
          .write(InvoicePaymentsCompanion(requestId: Value(requestId)));
    }
    if (overpaidMinor > 0) {
      // More arrived than the invoice needed (doc 18 §6.7): the rest is
      // the client's credit, in the currency that arrived, never income.
      final inv = await _invoice(invoiceId);
      final clientId = inv.clientId;
      if (clientId == null) throw StateError('The invoice has no client');
      if (transactionId != null) {
        await _checkWithinTransaction(
          transactionId,
          overpaidMinor,
          receivedCurrency ?? inv.currency,
        );
      }
      await _credit(
        clientId,
        kind: 'overpayment',
        amountMinor: overpaidMinor,
        currency: receivedCurrency ?? inv.currency,
        on: on,
        at: at,
        invoiceId: invoiceId,
        paymentId: cash,
        transactionId: transactionId,
      );
    }
    if (withheldMinor > 0) {
      final wht = await allocate(
        invoiceId,
        on: on,
        amountMinor: withheldMinor,
        at: at,
        kind: AllocationKind.withheldTax,
      );
      // The credit waiting for its certificate (mockup 08 B), linked to
      // the allocation (doc 15 §C.3). Kept out of the older tax screen's
      // credits until the tax work (§D) counts it per currency.
      final inv = await _invoice(invoiceId);
      await _db
          .into(_db.withheldTaxes)
          .insert(
            WithheldTaxesCompanion.insert(
              person: inv.client,
              amountMinor: withheldMinor,
              currency: Value(inv.currency),
              at: on.startInstant,
              certificate: Value(_certificate(certificate)),
              clientId: Value(inv.clientId),
              invoicePaymentId: Value(wht),
            ),
          );
    }
    if (bankChargeMinor > 0) {
      await allocate(
        invoiceId,
        on: on,
        amountMinor: bankChargeMinor,
        at: at,
        kind: AllocationKind.bankCharge,
      );
    }
  });

  static String? _certificate(String? n) {
    final t = n?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  /// Withholding recorded on consulting invoices and not reversed, with
  /// its certificate number when it came (mockups 04 and 08).
  Future<List<WhtCertificateRow>> withholdings() async {
    final reversed = {
      for (final p in await _db.select(_db.invoicePayments).get())
        if (p.reversesId != null) p.reversesId,
    };
    final rows =
        await (_db.select(_db.withheldTaxes)
              ..where((w) => w.invoicePaymentId.isNotNull())
              ..orderBy([(w) => OrderingTerm.desc(w.at)]))
            .get();
    final out = <WhtCertificateRow>[];
    for (final w in rows) {
      if (reversed.contains(w.invoicePaymentId)) continue;
      final p = await (_db.select(
        _db.invoicePayments,
      )..where((r) => r.id.equals(w.invoicePaymentId!))).getSingle();
      final inv = await _invoice(p.invoiceId);
      out.add((
        id: w.id,
        invoiceId: inv.id,
        number: inv.number,
        client: inv.client,
        amountMinor: w.amountMinor,
        currency: w.currency,
        on: CalendarDate.local(w.at),
        certificate: w.certificate,
      ));
    }
    return out;
  }

  /// Records or clears the certificate number of withholding [id].
  Future<void> setWhtCertificate(int id, String? number) async {
    await (_db.update(_db.withheldTaxes)..where((w) => w.id.equals(id))).write(
      WithheldTaxesCompanion(certificate: Value(_certificate(number))),
    );
  }

  /// Notes that the client says [invoiceId] was paid on [on] (doc 18
  /// §7.1). Unverified: it is not a payment, settles nothing and posts
  /// nothing; null [on] clears it.
  Future<void> noteClientReportedPaid(
    int invoiceId, {
    required CalendarDate? on,
    String? note,
  }) => (_db.update(_db.invoices)..where((i) => i.id.equals(invoiceId))).write(
    InvoicesCompanion(
      clientReportedPaidOn: Value(on == null ? null : dayKey(on)),
      clientReportedNote: Value(on == null ? null : note?.trim()),
    ),
  );

  /// Writes off what remains of [invoiceId] (owner default 11).
  Future<int> forfeit(
    int invoiceId, {
    required CalendarDate on,
    required String reason,
    required DateTime at,
  }) => _db.transaction(() async {
    final w = (await account(invoiceId)).forfeit(on: on, reason: reason);
    return _db
        .into(_db.invoiceWriteOffs)
        .insert(
          InvoiceWriteOffsCompanion.insert(
            invoiceId: invoiceId,
            amountMinor: w.amountMinor,
            reason: w.reason,
            onDay: dayKey(on),
            createdAt: at,
          ),
        );
  });

  /// Reverses write-off [id]: the receivable comes back; the row stays.
  Future<void> reverseWriteOff(
    int id, {
    required CalendarDate on,
    String? reason,
  }) => _db.transaction(() async {
    final w = await (_db.select(
      _db.invoiceWriteOffs,
    )..where((r) => r.id.equals(id))).getSingle();
    // A retry of the same reversal changes nothing.
    if (w.reversedOn != null) return;
    if (dayKey(on) < w.onDay) {
      throw StateError('A reversal cannot come before its write-off');
    }
    await (_db.update(
      _db.invoiceWriteOffs,
    )..where((r) => r.id.equals(id))).write(
      InvoiceWriteOffsCompanion(
        reversedOn: Value(dayKey(on)),
        reversalReason: Value(reason),
      ),
    );
  });

  /// Settles unbilled [entryIds] outside an invoice, with a receipt
  /// against the client; they can never be billed after.
  Future<int> payOutsideInvoice({
    required int clientId,
    required List<int> entryIds,
    required int amountMinor,
    required String currency,
    required CalendarDate on,
    required DateTime at,
  }) => _db.transaction(() async {
    positive(amountMinor, 'amountMinor');
    currencyCode(currency, 'currency');
    require(entryIds.isNotEmpty, entryIds, 'entryIds', 'names no entry');
    if (entryIds.toSet().length != entryIds.length) {
      throw DuplicateEntryError([
        for (final (i, id) in entryIds.indexed)
          if (entryIds.indexOf(id) != i) id,
      ]);
    }
    final settled = await (_db.select(
      _db.clientReceiptEntries,
    )..where((r) => r.hourEntryId.isIn(entryIds))).get();
    if (settled.isNotEmpty) {
      throw StateError('Entry ${settled.first.hourEntryId} is already paid');
    }
    final billed = await (_db.select(
      _db.hourEntries,
    )..where((h) => h.id.isIn(entryIds) & h.invoiceId.isNotNull())).get();
    if (billed.isNotEmpty) {
      throw StateError('Entry ${billed.first.id} is billed; pay its invoice');
    }
    final receipt = await _db
        .into(_db.clientReceipts)
        .insert(
          ClientReceiptsCompanion.insert(
            clientId: clientId,
            receivedOn: dayKey(on),
            amountMinor: amountMinor,
            currency: currency,
            createdAt: at,
          ),
        );
    for (final e in entryIds) {
      await _db
          .into(_db.clientReceiptEntries)
          .insert(
            ClientReceiptEntriesCompanion.insert(
              receiptId: receipt,
              hourEntryId: Value(e),
            ),
          );
    }
    return receipt;
  });

  /// The invoice's receivable, rebuilt from its rows.
  Future<InvoiceAccount> account(int invoiceId) async {
    final inv = await _invoice(invoiceId);
    final client = inv.clientId == null
        ? null
        : await this.client(inv.clientId!);
    final issued = inv.status == 'issued';
    final account = InvoiceAccount(
      totalMinor: inv.feesMinor + inv.costsMinor,
      issuedOn: issued ? CalendarDate.local(inv.issuedOn) : null,
      dueOn: issued && inv.dueOn != null
          ? CalendarDate.local(inv.dueOn!)
          : null,
      graceDays: client?.graceDays ?? 0,
    );
    final payments = await _paymentRows(invoiceId);
    final writeOffs = await _writeOffRows(invoiceId);
    // Replayed in date order: payments and their reversals in the order
    // they were recorded, then write-offs, then their reversals, on each
    // day. A reversed payment is kept with its reversal date, so a report
    // as at an earlier day still counts it.
    final made = <int, Allocation>{};
    final events = <(int, int, int, void Function())>[];
    for (final p in payments) {
      final day = CalendarDate.local(p.paidOn);
      final reverses = p.reversesId;
      if (reverses == null) {
        events.add((
          dayKey(day),
          0,
          p.id,
          () => account.pay(
            made[p.id] = Allocation(
              on: day,
              amountMinor: p.appliedMinor,
              kind: _kind(p),
            ),
          ),
        ));
      } else {
        events.add((
          dayKey(day),
          0,
          p.id,
          () => account.reverseAllocation(made[reverses]!, on: day),
        ));
      }
    }
    for (final w in writeOffs) {
      late WriteOff made;
      events.add((
        w.onDay,
        1,
        w.id,
        () => made = account.restoreWriteOff(
          on: dayOf(w.onDay),
          amountMinor: w.amountMinor,
          reason: w.reason,
        ),
      ));
      if (w.reversedOn != null) {
        events.add((
          w.reversedOn!,
          2,
          w.id,
          () => account.reverse(
            made,
            on: dayOf(w.reversedOn!),
            reason: w.reversalReason,
          ),
        ));
      }
    }
    events.sort(
      (a, b) => a.$1 != b.$1
          ? a.$1.compareTo(b.$1)
          : a.$2 != b.$2
          ? a.$2.compareTo(b.$2)
          : a.$3.compareTo(b.$3),
    );
    for (final e in events) {
      e.$4();
    }
    return account;
  }

  static AllocationKind _kind(InvoicePaymentRecord p) =>
      AllocationKind.values.where((k) => k.name == p.kind).firstOrNull ??
      (p.bankCharge ? AllocationKind.bankCharge : AllocationKind.payment);

  /// An entry's status, inherited from its invoice (doc 16 §9).
  Future<EntryPaymentStatus> entryStatus(int entryId) async {
    final h = await (_db.select(
      _db.hourEntries,
    )..where((r) => r.id.equals(entryId))).getSingle();
    final settled = await (_db.select(
      _db.clientReceiptEntries,
    )..where((r) => r.hourEntryId.equals(entryId))).getSingleOrNull();
    return entryPaymentStatus(
      invoice: h.invoiceId == null ? null : await account(h.invoiceId!),
      paidOutsideInvoice: settled != null,
    );
  }

  /// Earned, invoiced, cash received, withholding, charges, outstanding,
  /// written off and realised FX for [clientId] in [currency], side by
  /// side (doc 16 §9), as at the end of [asOf]: work and events dated
  /// after it are left out, so a later event never changes the report.
  ///
  /// Retiring (DB-40): no screen or provider reads it; only the money audit
  /// tests do, as a cross-check of the consulting figures. It goes once
  /// those checks read the journal's query layer instead.
  Future<BillingPosition> position(
    int clientId,
    String currency, {
    required CalendarDate asOf,
  }) async {
    final entries =
        await (_db.select(_db.hourEntries)..where(
              (h) =>
                  h.clientId.equals(clientId) &
                  h.billable.equals(true) &
                  // A running timer has no minutes yet.
                  h.timerStartedAt.isNull() &
                  h.minutes.isBiggerThanValue(0) &
                  h.day.isSmallerThanValue(asOf.addDays(1).startInstant),
            ))
            .get();
    // Priced per rate line, rounded once per line as on an invoice.
    final earned = feeLinesFromSnapshots([
      for (final h in entries)
        if (h.rateCurrency == currency && h.rateSnapshotMinor != null)
          (
            TimeEntry(
              id: h.id,
              date: CalendarDate.local(h.day),
              minutes: h.minutes,
              task: h.what,
            ),
            _snapshotOf(h),
          ),
    ]).fold(0, (s, f) => s + f.amountMinor);
    final invoices =
        await (_db.select(_db.invoices)..where(
              (i) =>
                  i.clientId.equals(clientId) &
                  i.currency.equals(currency) &
                  i.status.equals('issued'),
            ))
            .get();
    var invoiced = 0;
    var cash = 0;
    var withheld = 0;
    var charges = 0;
    var outstanding = 0;
    var writtenOff = 0;
    var fx = 0;
    for (final i in invoices) {
      if (CalendarDate.local(i.issuedOn).isAfter(asOf)) continue;
      final a = await account(i.id);
      invoiced += a.totalMinor;
      cash += a.appliedOfOn(AllocationKind.payment, asOf);
      withheld += a.appliedOfOn(AllocationKind.withheldTax, asOf);
      charges += a.appliedOfOn(AllocationKind.bankCharge, asOf);
      outstanding += a.outstandingMinorOn(asOf);
      writtenOff += a.badDebtMinorOn(asOf);
      fx += await realisedFx(i.id, asOf: asOf);
    }
    return BillingPosition(
      currency: currency,
      earnedMinor: earned,
      invoicedMinor: invoiced,
      cashReceivedMinor: cash,
      withheldTaxMinor: withheld,
      bankChargesMinor: charges,
      outstandingMinor: outstanding,
      writtenOffMinor: writtenOff,
      fxDifferenceReferenceMinor: fx,
    );
  }

  /// The double entries for [invoiceId] as its rows stand: issue, each
  /// allocation and reversal, each write-off and reversal. Read-time,
  /// like the business books (doc 15 §A.1); balanced per currency.
  ///
  /// Retiring (DB-40): a second read-time journal that no screen reads;
  /// only tests do. The stored journal (`journal_entries`, `postings`) is
  /// the one the app reads. It goes with [position].
  Future<List<BillingPosting>> journal(int invoiceId) async {
    final inv = await _invoice(invoiceId);
    if (inv.status != 'issued') return const [];
    final payments = await _paymentRows(invoiceId);
    final writeOffs = await _writeOffRows(invoiceId);
    return invoicePostings(
      currency: inv.currency,
      issuedOn: CalendarDate.local(inv.issuedOn),
      feesMinor: inv.feesMinor,
      reimbursedMinor: inv.costsMinor,
      allocations: [
        for (final p in payments)
          (
            on: CalendarDate.local(p.paidOn),
            amountMinor: p.appliedMinor,
            kind: _kind(p),
            reversal: p.reversesId != null,
          ),
      ],
      writeOffs: [
        for (final w in writeOffs)
          (
            on: dayOf(w.onDay),
            amountMinor: w.amountMinor,
            reversedOn: w.reversedOn == null ? null : dayOf(w.reversedOn!),
          ),
      ],
    );
  }

  /// Attaches an eTIMS document issued outside the app to [invoiceId] and
  /// stores which component it matches (owner default 1: a mismatch is
  /// `none`, a warning, never a block). Never revenue.
  Future<int> attachEtims(
    int invoiceId, {
    required String reference,
    required CalendarDate on,
    required int amountMinor,
    required String currency,
    required DateTime at,
    int? documentId,
  }) async {
    final figures = await figuresOf(invoiceId);
    final doc = EtimsDocument(
      reference: reference.trim(),
      date: on,
      amountMinor: amountMinor,
      currency: currency,
    );
    final match = figures.reference == null
        ? EtimsMatch.none
        : doc.reconcile(figures);
    return _db
        .into(_db.etimsDocuments)
        .insert(
          EtimsDocumentsCompanion.insert(
            invoiceId: Value(invoiceId),
            reference: doc.reference,
            onDay: dayKey(on),
            amountMinor: amountMinor,
            currency: currency,
            documentId: Value(documentId),
            matchedComponent: Value(match.name),
            createdAt: at,
          ),
        );
  }

  /// The invoice's figures from its stored lines and frozen snapshot.
  Future<InvoiceFigures> figuresOf(int invoiceId) async {
    final inv = await _invoice(invoiceId);
    final lines = await (_db.select(
      _db.invoiceLines,
    )..where((l) => l.invoiceId.equals(invoiceId))).get();
    final fees = [
      for (final l in lines)
        if (l.kind == 'fees' && l.minutes != null)
          ...feeLinesFromSnapshots([
            (
              TimeEntry(
                id: l.id,
                date: CalendarDate(1970, 1, 1),
                minutes: l.minutes!,
                task: l.name,
              ),
              DayRate(
                amountMinor: l.rateMinor!,
                currency: l.rateCurrency!,
                effectiveFrom: CalendarDate(1970, 1, 1),
                minutesPerDay: l.minutesPerDay!,
              ),
            ),
          ]),
    ];
    final costs = [
      for (final l in lines)
        if (l.kind == 'cost')
          Reimbursement(
            amountMinor: l.amountMinor,
            currency: inv.currency,
            costs: const [],
          ),
    ];
    final rate = inv.fxRateMicros;
    return InvoiceFigures(
      fees: fees,
      reimbursements: costs,
      reference: rate == null || inv.referenceCurrency == null
          ? null
          : FxSnapshot(
              from: inv.currency,
              to: inv.referenceCurrency!,
              rateMicros: rate,
              date: dayOf(inv.fxDate!),
              source: inv.fxSource ?? '',
            ),
    );
  }

  /// [invoiceId]'s package: as saved, else invoice, timesheet, its
  /// expenses' receipts, its attachments and eTIMS documents, ordered by
  /// the client's saved default (owner default 6).
  Future<List<PackageItem>> packageOf(int invoiceId) async {
    final saved =
        await (_db.select(_db.invoicePackageItems)
              ..where((p) => p.invoiceId.equals(invoiceId))
              ..orderBy([(p) => OrderingTerm.asc(p.position)]))
            .get();
    final etims = await (_db.select(
      _db.etimsDocuments,
    )..where((e) => e.invoiceId.equals(invoiceId))).get();
    final etimsDocs = {for (final e in etims) ?e.documentId};
    PackageItemKind kindOf(int doc) => etimsDocs.contains(doc)
        ? PackageItemKind.etims
        : PackageItemKind.receipt;
    if (saved.isNotEmpty) {
      return [
        for (final p in saved)
          PackageItem(
            p.documentId == null
                ? PackageItemKind.values.byName(p.generatedKind!)
                : kindOf(p.documentId!),
            documentId: p.documentId,
            included: p.included,
          ),
      ];
    }
    final receipts = await _db
        .customSelect(
          'SELECT DISTINCT e.receipt_document_id AS d FROM '
          'reimbursable_expenses e JOIN expense_allocations a ON '
          'a.expense_id = e.id JOIN invoice_lines l ON l.id = '
          'a.invoice_line_id WHERE l.invoice_id = ? AND '
          'e.receipt_document_id IS NOT NULL ORDER BY e.spent_on, e.id',
          variables: [Variable(invoiceId)],
        )
        .map((r) => r.read<int>('d'))
        .get();
    final attached =
        await (_db.select(_db.documentFiles)
              ..where((f) => f.invoiceId.equals(invoiceId))
              ..orderBy([(f) => OrderingTerm.asc(f.position)]))
            .map((f) => f.id)
            .get();
    final docs = {...receipts, ...attached, ...etimsDocs};
    final items = [
      const PackageItem(PackageItemKind.invoice),
      const PackageItem(PackageItemKind.timesheet),
      for (final d in docs) PackageItem(kindOf(d), documentId: d),
    ];
    final inv = await _invoice(invoiceId);
    if (inv.clientId == null) return items;
    final defaults =
        await (_db.select(_db.clientPackageDefaults)
              ..where((d) => d.clientId.equals(inv.clientId!))
              ..orderBy([(d) => OrderingTerm.asc(d.position)]))
            .get();
    return orderByKinds(items, [
      for (final d in defaults)
        (kind: PackageItemKind.values.byName(d.itemKind), included: d.included),
    ]);
  }

  /// The eTIMS invoices attached to [invoiceId], oldest first.
  Future<List<EtimsDocumentRecord>> etimsOf(int invoiceId) =>
      (_db.select(_db.etimsDocuments)
            ..where((e) => e.invoiceId.equals(invoiceId))
            ..orderBy([(e) => OrderingTerm.asc(e.id)]))
          .get();

  /// A kept document as it was added, never changed.
  Future<DocumentFileRecord> document(int id) => (_db.select(
    _db.documentFiles,
  )..where((f) => f.id.equals(id))).getSingle();

  /// Saves [items] as [invoiceId]'s package and, with [forClient], their
  /// kind order as the client's default. Kept documents are untouched.
  Future<void> savePackage(
    int invoiceId,
    List<PackageItem> items, {
    bool forClient = false,
  }) => _db.transaction(() async {
    await (_db.delete(
      _db.invoicePackageItems,
    )..where((p) => p.invoiceId.equals(invoiceId))).go();
    for (final (n, item) in items.indexed) {
      await _db
          .into(_db.invoicePackageItems)
          .insert(
            InvoicePackageItemsCompanion.insert(
              invoiceId: invoiceId,
              documentId: Value(item.documentId),
              generatedKind: Value(
                item.documentId == null ? item.kind.name : null,
              ),
              position: n,
              included: Value(item.included),
            ),
          );
    }
    final client = (await _invoice(invoiceId)).clientId;
    if (!forClient || client == null) return;
    await (_db.delete(
      _db.clientPackageDefaults,
    )..where((d) => d.clientId.equals(client))).go();
    for (final (n, k) in kindOrder(items).indexed) {
      await _db
          .into(_db.clientPackageDefaults)
          .insert(
            ClientPackageDefaultsCompanion.insert(
              clientId: client,
              itemKind: k.kind.name,
              position: n,
              included: Value(k.included),
            ),
          );
    }
  });

  // Reads and edits for the consulting screens (doc 16 §13).

  /// Money received from clients from [from] to [to], both included, per
  /// currency in the currency that landed (DB-7). Never summed across
  /// currencies. Counted once each:
  ///  * live cash payments on invoices (`kind` payment or older rows),
  ///    at what landed; a reversed payment and its reversal cancel, and a
  ///    payment made from the client's credit is not new money;
  ///  * receipts kept as the client's credit (an overpayment or a receipt
  ///    not yet applied), unless reversed;
  ///  * receipts outside an invoice, unless the same transaction is
  ///    already counted above.
  /// Withholding and bank charges are not money received.
  Future<Map<String, int>> receivedBetween(
    CalendarDate from,
    CalendarDate to,
  ) async {
    final lo = dayKey(from);
    final hi = dayKey(to);
    bool within(int day) => day >= lo && day <= hi;
    final out = <String, int>{};
    void add(String currency, int minor) =>
        out[currency] = (out[currency] ?? 0) + minor;
    final counted = <int>{};
    final payments = await _db.select(_db.invoicePayments).get();
    final reversed = {for (final p in payments) ?p.reversesId};
    final credits = await _db.select(_db.clientCredits).get();
    final creditReversed = {for (final c in credits) ?c.reversesId};
    final fromCredit = {
      for (final c in credits)
        if (c.kind == 'applied') ?c.paymentId,
    };
    for (final p in payments) {
      if (p.reversesId != null || reversed.contains(p.id)) continue;
      if ((p.kind ?? 'payment') != 'payment') continue;
      if (fromCredit.contains(p.id)) continue;
      if (p.transactionId case final t?) counted.add(t);
      if (!within(dayKey(CalendarDate.local(p.paidOn)))) continue;
      add(p.receivedCurrency, p.receivedMinor);
    }
    for (final c in credits) {
      if (c.kind != 'overpayment' && c.kind != 'unapplied') continue;
      if (c.amountMinor <= 0 || c.reversesId != null) continue;
      if (creditReversed.contains(c.id)) continue;
      if (c.transactionId case final t?) counted.add(t);
      if (within(c.onDay)) add(c.currency, c.amountMinor);
    }
    for (final r in await (_db.select(
      _db.clientReceipts,
    )..where((r) => r.receivedOn.isBetweenValues(lo, hi))).get()) {
      if (r.transactionId case final t? when counted.contains(t)) continue;
      add(r.currency, r.amountMinor);
    }
    return out;
  }

  /// Clients not archived, by name.
  Future<List<ClientRecord>> clients() =>
      (_db.select(_db.clients)
            ..where((c) => c.archivedAt.isNull())
            ..orderBy([(c) => OrderingTerm.asc(c.name)]))
          .get();

  /// Entries with a client from [from] to [to], both included, by day.
  Future<List<HourEntryRecord>> entries({
    required CalendarDate from,
    required CalendarDate to,
    int? clientId,
  }) =>
      (_db.select(_db.hourEntries)
            ..where(
              (h) =>
                  h.clientId.isNotNull() &
                  (clientId == null
                      ? const Constant(true)
                      : h.clientId.equals(clientId)) &
                  h.day.isBiggerOrEqualValue(from.startInstant) &
                  h.day.isSmallerThanValue(to.addDays(1).startInstant),
            )
            ..orderBy([
              (h) => OrderingTerm.asc(h.day),
              (h) => OrderingTerm.asc(h.id),
            ]))
          .get();

  /// The entry whose timer is running; null when none is.
  Future<HourEntryRecord?> runningTimer() =>
      (_db.select(_db.hourEntries)
            ..where((h) => h.timerStartedAt.isNotNull())
            ..limit(1))
          .getSingleOrNull();

  /// Starts a timer on [task] for [clientId] today; one at a time.
  Future<int> startTimer({
    required int clientId,
    required String task,
    required DateTime at,
    bool billable = true,
  }) async {
    if (await runningTimer() != null) throw StateError('A timer is running');
    return _entry(
      clientId: clientId,
      date: CalendarDate.local(at),
      minutes: 0,
      task: task,
      at: at,
      billable: billable,
      timerStartedAt: at,
    );
  }

  /// Stops timer [id] at [at]: its minutes are the exact time run, to the
  /// nearest minute (at least one), with no block rounding.
  Future<int> stopTimer(int id, {required DateTime at}) async {
    final h = await _hourEntry(id);
    final started = h.timerStartedAt;
    if (started == null) throw StateError('No timer on entry $id');
    final seconds = at.difference(started).inSeconds;
    final minutes = seconds <= 90 ? 1 : (seconds + 30) ~/ 60;
    await (_db.update(_db.hourEntries)..where((r) => r.id.equals(id))).write(
      HourEntriesCompanion(
        minutes: Value(minutes),
        timerStartedAt: const Value(null),
        startedAt: Value(started),
        endedAt: Value(at),
      ),
    );
    return minutes;
  }

  /// Sets or clears the start and end of unbilled entry [id]. Context
  /// only: its minutes, and so its amount, do not change.
  Future<void> setWorkTimes(int id, DateTime? startedAt, DateTime? endedAt) =>
      _db.transaction(() async {
        checkWorkTimes(startedAt, endedAt);
        await _checkOpen([id]);
        await (_db.update(
          _db.hourEntries,
        )..where((h) => h.id.equals(id))).write(
          HourEntriesCompanion(
            startedAt: Value(startedAt),
            endedAt: Value(endedAt),
          ),
        );
      });

  /// Refuses an end not after its start (the v90 rule kept by the app).
  static void checkWorkTimes(DateTime? startedAt, DateTime? endedAt) {
    if (startedAt != null && endedAt != null && !endedAt.isAfter(startedAt)) {
      throw ArgumentError.value(endedAt, 'endedAt', 'Must be after the start');
    }
  }

  Future<HourEntryRecord> _hourEntry(int id) =>
      (_db.select(_db.hourEntries)..where((h) => h.id.equals(id))).getSingle();

  /// Changes unbilled entries [ids]; a billed or settled entry is refused
  /// (its invoice holds it).
  Future<void> editEntries(
    List<int> ids, {
    int? minutes,
    String? task,
    bool? billable,
  }) => _db.transaction(() async {
    if (minutes != null && minutes <= 0) {
      throw ArgumentError.value(minutes, 'minutes');
    }
    await _checkOpen(ids);
    await (_db.update(_db.hourEntries)..where((h) => h.id.isIn(ids))).write(
      HourEntriesCompanion(
        minutes: minutes == null ? const Value.absent() : Value(minutes),
        task: task == null ? const Value.absent() : Value(task),
        what: task == null ? const Value.absent() : Value(task),
        billable: billable == null ? const Value.absent() : Value(billable),
      ),
    );
  });

  /// The colour entries [ids] show in on the Work calendar, as a palette
  /// key (see `checkCalendarColour`), or null for the default. Billed and
  /// settled entries take one too: a colour is no part of what was billed.
  /// Throws an [ArgumentError] for anything but a palette key.
  Future<void> setEntryColour(List<int> ids, String? colour) async {
    checkCalendarColour(colour);
    await (_db.update(_db.hourEntries)..where((h) => h.id.isIn(ids))).write(
      HourEntriesCompanion(colour: Value(colour)),
    );
  }

  /// Removes unbilled entries [ids].
  Future<void> deleteEntries(List<int> ids) => _db.transaction(() async {
    await _checkOpen(ids);
    await (_db.delete(_db.hourEntries)..where((h) => h.id.isIn(ids))).go();
  });

  Future<void> _checkOpen(List<int> ids) async {
    final billed = await (_db.select(
      _db.hourEntries,
    )..where((h) => h.id.isIn(ids) & h.invoiceId.isNotNull())).get();
    final settled = await (_db.select(
      _db.clientReceiptEntries,
    )..where((r) => r.hourEntryId.isIn(ids))).get();
    if (billed.isNotEmpty || settled.isNotEmpty) {
      throw StateError('Billed entries are kept as billed');
    }
  }

  /// Copies the week before [weekStart] into the week from it, day for
  /// day, each at the rate in force on its new day. Returns the new ids.
  Future<List<int>> copyLastWeek({
    required CalendarDate weekStart,
    required DateTime at,
  }) => _db.transaction(() async {
    final last = await entries(
      from: weekStart.addDays(-7),
      to: weekStart.addDays(-1),
    );
    return [
      for (final h in last)
        if (h.minutes > 0 && h.timerStartedAt == null)
          await logTime(
            clientId: h.clientId!,
            date: CalendarDate.local(h.day).addDays(7),
            minutes: h.minutes,
            task: h.task ?? h.what,
            billable: h.billable,
            contractId: h.contractId,
            at: at,
          ),
    ];
  });

  /// The day rate in force for [clientId] on [on], with the day it took
  /// effect; null when none is set.
  Future<BillingRateRecord?> rateOn(int clientId, CalendarDate on) =>
      (_db.select(_db.billingRates)
            ..where(
              (r) =>
                  r.clientId.equals(clientId) &
                  r.unit.equals('day') &
                  r.effectiveFrom.isSmallerOrEqualValue(dayKey(on)),
            )
            ..orderBy([
              (r) => OrderingTerm.desc(r.effectiveFrom),
              (r) => OrderingTerm.desc(r.id),
            ])
            ..limit(1))
          .getSingleOrNull();

  /// Reimbursable expenses, newest first, for [clientId] when given.
  Future<List<ReimbursableExpenseRecord>> expenses({int? clientId}) =>
      (_db.select(_db.reimbursableExpenses)
            ..where(
              (e) => clientId == null
                  ? const Constant(true)
                  : e.clientId.equals(clientId),
            )
            ..orderBy([
              (e) => OrderingTerm.desc(e.spentOn),
              (e) => OrderingTerm.desc(e.id),
            ]))
          .get();

  Future<ReimbursableExpenseRecord> expense(int id) => (_db.select(
    _db.reimbursableExpenses,
  )..where((e) => e.id.equals(id))).getSingle();

  /// The invoice [expenseId] is billed on; null while unbilled.
  Future<int?> expenseInvoice(int expenseId) async {
    final rows = await _db
        .customSelect(
          'SELECT l.invoice_id AS i FROM expense_allocations a JOIN '
          'invoice_lines l ON l.id = a.invoice_line_id WHERE a.expense_id = ?',
          variables: [Variable(expenseId)],
        )
        .get();
    return rows.firstOrNull?.read<int>('i');
  }

  /// How on-behalf expense [expenseId] is recovered, once an issued
  /// invoice bills it: the invoice, its issue day, and what it recovers
  /// in the invoice currency with its functional value at the invoice's
  /// reimbursement (else fees) rate. Null while unbilled or on a draft.
  Future<
    ({
      int invoiceId,
      int day,
      String currency,
      int amountMinor,
      int functional,
    })?
  >
  recoveryOf(int expenseId) async {
    final id = await expenseInvoice(expenseId);
    if (id == null) return null;
    final inv = await _invoice(id);
    if (inv.status != 'issued') return null;
    final e = await expense(expenseId);
    final minor = e.reimbursedMinor;
    if (minor == null) return null;
    final base = inv.referenceCurrency ?? referenceCurrency;
    var functional = minor;
    if (inv.currency != base) {
      final snap =
          inv.reimbursementFxSnapshotId ??
          inv.accountingFxSnapshotId ??
          inv.fxSnapshotId;
      if (snap == null) return null;
      functional = _at(await _fx(snap), minor, inv.currency, base);
    }
    return (
      invoiceId: id,
      day: dayKey(CalendarDate.local(inv.issuedOn)),
      currency: inv.currency,
      amountMinor: minor,
      functional: functional,
    );
  }

  /// Other expenses with the same supplier, day, amount and currency: a
  /// likely second claim for one cost.
  Future<List<ReimbursableExpenseRecord>> sameExpenses({
    required String supplier,
    required CalendarDate spentOn,
    required int amountMinor,
    required String currency,
    int? except,
  }) =>
      (_db.select(_db.reimbursableExpenses)..where(
            (e) =>
                e.supplier.lower().equals(supplier.trim().toLowerCase()) &
                e.spentOn.equals(dayKey(spentOn)) &
                e.amountMinor.equals(amountMinor) &
                e.currency.equals(currency) &
                (except == null
                    ? const Constant(true)
                    : e.id.equals(except).not()),
          ))
          .get();

  /// Saves an expense's details as the supplier gave them. A billed
  /// expense is refused.
  Future<void> editExpense(
    int id, {
    required String supplier,
    required CalendarDate spentOn,
    required int amountMinor,
    required String currency,
    int taxMinor = 0,
    bool paid = true,
    bool eligible = true,
    int? receiptDocumentId,
    String? note,
  }) => _db.transaction(() async {
    notBlank(supplier, 'supplier');
    positive(amountMinor, 'amountMinor');
    currencyCode(currency, 'currency');
    _taxWithin(taxMinor, amountMinor);
    if (await expenseInvoice(id) != null) {
      throw StateError('Expense $id is billed');
    }
    await (_db.update(
      _db.reimbursableExpenses,
    )..where((e) => e.id.equals(id))).write(
      ReimbursableExpensesCompanion(
        supplier: Value(supplier.trim()),
        spentOn: Value(dayKey(spentOn)),
        amountMinor: Value(amountMinor),
        currency: Value(currency),
        taxMinor: Value(taxMinor),
        paymentStatus: Value(paid ? 'paid' : 'unpaid'),
        eligible: Value(eligible),
        receiptDocumentId: Value(receiptDocumentId),
        note: Value(note),
      ),
    );
  });

  /// Consulting invoices (made as drafts on this path), newest first;
  /// void drafts left out.
  Future<List<InvoiceRecord>> consultingInvoices({int? clientId}) =>
      (_db.select(_db.invoices)
            ..where(
              (i) =>
                  i.requestId.isNotNull() &
                  i.status.isIn(const ['draft', 'issued']) &
                  (clientId == null
                      ? const Constant(true)
                      : i.clientId.equals(clientId)),
            )
            ..orderBy([
              (i) => OrderingTerm.desc(i.issuedOn),
              (i) => OrderingTerm.desc(i.id),
            ]))
          .get();

  Future<InvoiceRecord> invoice(int id) => _invoice(id);

  Future<List<InvoiceLineRecord>> linesOf(int invoiceId) =>
      (_db.select(_db.invoiceLines)
            ..where((l) => l.invoiceId.equals(invoiceId))
            ..orderBy([(l) => OrderingTerm.asc(l.id)]))
          .get();

  /// The expenses billed on [invoiceId], as the supplier gave them.
  Future<List<ReimbursableExpenseRecord>> expensesOf(int invoiceId) async {
    final ids = await _db
        .customSelect(
          'SELECT a.expense_id AS e FROM expense_allocations a JOIN '
          'invoice_lines l ON l.id = a.invoice_line_id WHERE l.invoice_id = ?',
          variables: [Variable(invoiceId)],
        )
        .map((r) => r.read<int>('e'))
        .get();
    return (_db.select(_db.reimbursableExpenses)
          ..where((e) => e.id.isIn(ids))
          ..orderBy([(e) => OrderingTerm.asc(e.spentOn)]))
        .get();
  }

  /// The allocations from [transactionId] that are neither reversed nor
  /// reversals, oldest first.
  Future<List<InvoicePaymentRecord>> _livePaymentsOf(int transactionId) async {
    final rows = await (_db.select(
      _db.invoicePayments,
    )..where((p) => p.transactionId.equals(transactionId))).get();
    final reversed = {
      for (final r in await (_db.select(
        _db.invoicePayments,
      )..where((p) => p.reversesId.isNotNull())).get())
        r.reversesId,
    };
    return [
      for (final r in rows)
        if (r.reversesId == null && !reversed.contains(r.id)) r,
    ];
  }

  /// Money in that could be [invoiceId]'s payment: inflows within
  /// [days] of [around] not yet linked to any invoice payment, nearest
  /// first. Matching is the person's choice; nothing is linked here.
  Future<List<ReceiptCandidate>> receiptCandidates(
    int invoiceId, {
    required CalendarDate around,
    int days = 45,
  }) async {
    final from = around.addDays(-days).startInstant;
    final to = around.addDays(days + 1).startInstant;
    final q =
        _db.select(_db.transactions).join([
          innerJoin(
            _db.accounts,
            _db.accounts.id.equalsExp(_db.transactions.accountId),
          ),
        ])..where(
          _db.transactions.direction.equals(TransactionDirection.inflow.name) &
              _db.transactions.occurredAt.isBetweenValues(from, to),
        );
    final out = <ReceiptCandidate>[];
    for (final r in await q.get()) {
      final t = r.readTable(_db.transactions);
      // Already paying this invoice, or another client's: not offered.
      // Otherwise offered for what it has left to give.
      final live = await _livePaymentsOf(t.id);
      if (live.any((p) => p.invoiceId == invoiceId)) continue;
      if (!await _clientMayShare(t.id, invoiceId)) continue;
      final left = t.amountMinor - await _takenFrom(t.id);
      if (left <= 0) continue;
      out.add(
        ReceiptCandidate(
          transactionId: t.id,
          on: CalendarDate.local(t.occurredAt),
          amountMinor: left,
          currency: t.currency,
          account: r.readTable(_db.accounts).name,
          from: t.counterpartyName,
        ),
      );
    }
    int gap(ReceiptCandidate c) =>
        c.on.startInstant.difference(around.startInstant).inHours.abs();
    out.sort((a, b) => gap(a).compareTo(gap(b)));
    return out;
  }

  /// The Books postings for issued invoice [invoiceId] (doc 18 §6), with
  /// what could not be posted yet. Derived from the records each time;
  /// nothing here is stored or rewritten.
  Future<InvoiceBooks> booksOf(int invoiceId) async {
    final inv = await _invoice(invoiceId);
    if (inv.status == 'draft') throw StateError('Not issued');
    final base = inv.referenceCurrency ?? referenceCurrency;
    var micros = 1000000;
    int? costMicros;
    int? inverse;
    int? costInverse;
    if (inv.currency != base) {
      final id = inv.accountingFxSnapshotId ?? inv.fxSnapshotId;
      if (id == null) {
        throw MissingRateError(
          inv.currency,
          base,
          CalendarDate.local(inv.issuedOn),
        );
      }
      final fx = await _fx(id);
      micros = fx.rateMicros;
      inverse = fx.inverseRateMicros;
      if (inv.reimbursementFxSnapshotId case final r?) {
        final cost = await _fx(r);
        costMicros = cost.rateMicros;
        costInverse = cost.inverseRateMicros;
      }
    }
    final costs = <PostableCost>[];
    if (inv.costsMinor > 0) {
      final expenses = await expensesOf(invoiceId);
      final byBasis = <String?, int>{};
      for (final e in expenses) {
        byBasis[e.basis] = (byBasis[e.basis] ?? 0) + (e.reimbursedMinor ?? 0);
      }
      final named = byBasis.values.fold(0, (s, v) => s + v);
      // Whatever the lines do not explain is held apart, never income.
      if (named != inv.costsMinor) {
        byBasis[null] = (byBasis[null] ?? 0) + inv.costsMinor - named;
      }
      for (final MapEntry(:key, :value) in byBasis.entries) {
        if (value != 0) costs.add(PostableCost(value, key));
      }
    }
    final applied =
        await (_db.select(_db.clientCredits)..where(
              (c) => c.invoiceId.equals(invoiceId) & c.kind.equals('applied'),
            ))
            .get();
    final fromCredit = {for (final c in applied) c.paymentId};
    // Credit in a foreign currency leaves Client credit at what it was
    // held at; the difference from the receivable's carrying value is
    // realised FX.
    final creditValue = <int, int>{};
    if (applied.isNotEmpty && inv.currency != base) {
      final values = await _creditValues(clientId: inv.clientId);
      for (final c in applied) {
        if ((c.paymentId, values[c.id]) case (final p?, final f?)) {
          creditValue[p] = -f;
        }
      }
    }
    return postInvoice(
      PostableInvoice(
        id: inv.id,
        issuedOn: dayKey(CalendarDate.local(inv.issuedOn)),
        currency: inv.currency,
        functionalCurrency: base,
        feesMinor: inv.feesMinor,
        accountingRateMicros: micros,
        reimbursementRateMicros: costMicros,
        accountingInverseMicros: inverse,
        reimbursementInverseMicros: costInverse,
        costs: costs,
      ),
      allocations: [
        for (final p in await _paymentRows(invoiceId))
          PostableAllocation(
            receivedBaseMinor:
                creditValue[p.id] ?? await _thirdCurrencyValue(p, base),
            fromCredit:
                fromCredit.contains(p.id) || fromCredit.contains(p.reversesId),
            id: p.id,
            day: dayKey(CalendarDate.local(p.paidOn)),
            kind: p.kind ?? 'payment',
            appliedMinor: p.appliedMinor,
            // Withholding with its certificate's KES amount (schema 87)
            // posts at that documented amount (doc 18 §6.5, policy 2).
            receivedMinor: _certified(p, inv.currency, base)
                ? p.certificateBaseMinor!
                : p.receivedMinor,
            receivedCurrency: _certified(p, inv.currency, base)
                ? base
                : p.receivedCurrency,
            linked: p.transactionId != null,
            reversesId: p.reversesId,
          ),
      ],
      writeOffs: [
        for (final w in await _writeOffRows(invoiceId))
          PostableWriteOff(
            id: w.id,
            day: w.onDay,
            amountMinor: w.amountMinor,
            reversedOn: w.reversedOn,
          ),
      ],
    );
  }

  /// Matches confirmed, unlinked payment [paymentId] to bank or M-Pesa
  /// transaction [transactionId] (doc 18 §7.2) without rewriting it: the
  /// unlinked row is reversed with a reason and a linked one is recorded
  /// on the same day. Refused past the transaction's amount.
  Future<int> matchPayment(
    int paymentId, {
    required int transactionId,
    required DateTime at,
  }) => _db.transaction(() async {
    final p = await (_db.select(
      _db.invoicePayments,
    )..where((r) => r.id.equals(paymentId))).getSingle();
    if (p.transactionId != null) throw StateError('Already matched');
    if ((await _livePaymentsOf(transactionId))
        .any((l) => l.invoiceId == p.invoiceId)) {
      throw StateError('That transaction already pays this invoice');
    }
    await _sameClient(transactionId, p.invoiceId);
    final on = CalendarDate.local(p.paidOn);
    await reverseAllocation(
      paymentId,
      on: on,
      reason: 'Matched to transaction $transactionId',
      at: at,
    );
    await _checkWithinTransaction(
      transactionId,
      p.receivedMinor,
      p.receivedCurrency,
    );
    return _db
        .into(_db.invoicePayments)
        .insert(
          p
              .toCompanion(false)
              .copyWith(
                id: const Value.absent(),
                transactionId: Value(transactionId),
                requestId: const Value(null),
                reason: const Value(null),
                createdAt: Value(at),
              ),
        );
  });

  /// Live cash payments across consulting invoices: (payment, invoice).
  Future<List<(InvoicePaymentRecord, InvoiceRecord)>> livePayments() async {
    final all = await _db.select(_db.invoicePayments).get();
    final reversed = {for (final r in all) ?r.reversesId};
    // Paid from a client's credit: not money to match.
    final fromCredit = {
      for (final c in await creditsOf())
        if (c.kind == 'applied') ?c.paymentId,
    };
    final out = <(InvoicePaymentRecord, InvoiceRecord)>[];
    for (final p in all) {
      if (p.reversesId != null || reversed.contains(p.id)) continue;
      if (fromCredit.contains(p.id)) continue;
      if ((p.kind ?? 'payment') != 'payment') continue;
      final inv = await _invoice(p.invoiceId);
      if (inv.requestId == null) continue;
      out.add((p, inv));
    }
    return out;
  }

  /// The legacy reconciliation report (doc 18 §11), read only.
  Future<List<LegacyReportRow>> legacyReconciliation() async {
    final rows = await (_db.select(
      _db.invoices,
    )..where((i) => i.status.isNotIn(const ['draft']))).get();
    return legacyReport([
      for (final i in rows)
        LegacyInvoiceFacts(
          id: i.id,
          number: i.number,
          client: i.client,
          clientId: i.clientId,
          issuedDay: dayKey(CalendarDate.local(i.issuedOn)),
          currency: i.currency,
          totalMinor: i.feesMinor + i.costsMinor + i.vatMinor - i.discountMinor,
          consulting: i.requestId != null,
          saleId: i.saleId,
          duplicateOfId: i.duplicateOfId,
          resolution: i.duplicateResolution,
        ),
    ]);
  }

  /// Records how the person resolved legacy invoice [legacyId] against
  /// consulting invoice [consultingId]: `kept_both`, `void_this` or
  /// `merged`. Nothing is deleted; the consulting invoice posts the Books.
  Future<void> resolveDuplicate(
    int legacyId, {
    required int consultingId,
    required String resolution,
  }) async {
    if (!const {'kept_both', 'void_this', 'merged'}.contains(resolution)) {
      throw ArgumentError.value(resolution, 'resolution');
    }
    final l = await _invoice(legacyId);
    final c = await _invoice(consultingId);
    if (l.requestId != null || c.requestId == null) {
      throw StateError('Pair a legacy invoice with a consulting one');
    }
    await (_db.update(_db.invoices)..where((i) => i.id.equals(legacyId))).write(
      InvoicesCompanion(
        duplicateOfId: Value(consultingId),
        duplicateResolution: Value(resolution),
        legacySource: const Value('legacy'),
      ),
    );
  }

  /// Refuses [moreMinor] in [currency] from [transactionId] when, with
  /// what its live allocations and credits already take, it would exceed
  /// the transaction's amount (doc 18 §7.3 rule 1).
  Future<void> _checkWithinTransaction(
    int transactionId,
    int moreMinor,
    String currency,
  ) async {
    final t = await (_db.select(
      _db.transactions,
    )..where((r) => r.id.equals(transactionId))).getSingleOrNull();
    if (t == null) return; // Not in this space's records: nothing to check.
    if (t.currency != currency) {
      throw StateError(
        'The transaction is in ${t.currency}; the receipt says $currency',
      );
    }
    final taken = await _takenFrom(transactionId);
    if (taken + moreMinor > t.amountMinor) {
      throw AllocationExceedsTransaction(
        transactionId,
        t.amountMinor,
        taken + moreMinor,
      );
    }
  }

  /// What [transactionId] is already claimed for anywhere: consulting
  /// payments and credits, sales, quick records and receipts (DB-3).
  Future<int> _takenFrom(int transactionId) async =>
      (await transactionClaims(_db, only: transactionId))[transactionId] ?? 0;

  /// Whether [transactionId] may also pay [invoiceId]: whatever it already
  /// pays or credits is that invoice's client's.
  Future<bool> _clientMayShare(int transactionId, int invoiceId) async {
    final client = (await _invoice(invoiceId)).clientId;
    for (final p in await _livePaymentsOf(transactionId)) {
      if ((await _invoice(p.invoiceId)).clientId != client) return false;
    }
    for (final c in await (_db.select(
      _db.clientCredits,
    )..where((c) => c.transactionId.equals(transactionId))).get()) {
      if (c.clientId != client) return false;
    }
    return true;
  }

  Future<void> _sameClient(int transactionId, int invoiceId) async {
    if (!await _clientMayShare(transactionId, invoiceId)) {
      throw StateError('That transaction pays another client');
    }
  }

  /// Pays several issued invoices of one client from one receipt
  /// [transactionId] (doc 18 §7.3): [parts] maps each invoice to what it
  /// takes, in the receipt's currency, which must be each invoice's own.
  /// All parts are kept, or none; past the receipt's amount, refused. A
  /// retry of parts already linked changes nothing.
  Future<void> payInvoices({
    required int transactionId,
    required Map<int, int> parts,
    required CalendarDate on,
    required DateTime at,
  }) => _db.transaction(() async {
    if (parts.isEmpty) throw ArgumentError.value(parts, 'parts');
    final clients = {
      for (final id in parts.keys) (await _invoice(id)).clientId,
    };
    if (clients.length != 1 || clients.single == null) {
      throw StateError('One receipt pays invoices of one client');
    }
    for (final MapEntry(key: id, value: minor) in parts.entries) {
      await recordPayment(
        id,
        on: on,
        at: at,
        paidMinor: minor,
        transactionId: transactionId,
      );
    }
  });

  /// What [p], received in a third currency, was worth in [base] at the
  /// rate confirmed with it; null otherwise or when no rate was given.
  /// Withheld tax on a foreign invoice whose certificate's amount in the
  /// functional currency [base] is entered.
  static bool _certified(InvoicePaymentRecord p, String code, String base) =>
      p.kind == 'withheldTax' &&
      p.certificateBaseMinor != null &&
      p.receivedCurrency == code &&
      code != base;

  /// Records the KES (functional currency) amount on the KRA certificate
  /// for withheld-tax row [paymentId] (mockup 23 B), as documented; the
  /// Books then post the credit at it (owner policy). Only fills an empty
  /// amount: a different one later is refused, never overwritten.
  Future<void> setCertificateAmount(int paymentId, int baseMinor) =>
      _db.transaction(() async {
        final p = await (_db.select(
          _db.invoicePayments,
        )..where((r) => r.id.equals(paymentId))).getSingle();
        if (p.kind != 'withheldTax') {
          throw StateError('Payment $paymentId is not withheld tax');
        }
        if (p.reversesId != null) {
          throw StateError('Payment $paymentId is a reversal');
        }
        positive(baseMinor, 'baseMinor');
        if (p.certificateBaseMinor == baseMinor) return;
        if (p.certificateBaseMinor != null) {
          throw StateError('The certificate amount is already recorded');
        }
        await (_db.update(
          _db.invoicePayments,
        )..where((r) => r.id.equals(paymentId))).write(
          InvoicePaymentsCompanion(certificateBaseMinor: Value(baseMinor)),
        );
      });

  Future<int?> _thirdCurrencyValue(InvoicePaymentRecord p, String base) async {
    final inv = await _invoice(p.invoiceId);
    final x = p.receivedCurrency;
    if (x == inv.currency || x == base) return null;
    final id = p.statutoryFxSnapshotId;
    if (id == null) return null;
    final snap = await _fx(id);
    if (snap.fromCurrency != x || snap.toCurrency != base) return null;
    return _at(snap, p.receivedMinor, x, base);
  }

  /// Every credit movement of [clientId] (all clients when null), oldest
  /// first: append-only, the balance is the sum.
  Future<List<ClientCreditRecord>> creditsOf({int? clientId}) {
    final q = _db.select(_db.clientCredits);
    if (clientId != null) q.where((c) => c.clientId.equals(clientId));
    q.orderBy([(c) => OrderingTerm(expression: c.id)]);
    return q.get();
  }

  /// What [clientId] has in credit in [currency].
  Future<int> creditBalance(int clientId, String currency) async => [
    for (final c in await creditsOf(clientId: clientId))
      if (c.currency == currency) c.amountMinor,
  ].fold<int>(0, (s, v) => s + v);

  Future<int> _credit(
    int clientId, {
    required String kind,
    required int amountMinor,
    required String currency,
    required CalendarDate on,
    required DateTime at,
    int? invoiceId,
    int? paymentId,
    int? transactionId,
    String? reason,
    DateTime? approvedAt,
    String? requestId,
  }) => _db
      .into(_db.clientCredits)
      .insert(
        ClientCreditsCompanion.insert(
          clientId: clientId,
          currency: currencyCode(currency, 'currency'),
          amountMinor: amountMinor,
          kind: kind,
          invoiceId: Value(invoiceId),
          paymentId: Value(paymentId),
          transactionId: Value(transactionId),
          onDay: dayKey(on),
          reason: Value(reason?.trim()),
          approvedAt: Value(approvedAt),
          requestId: Value(requestId),
          createdAt: at,
        ),
      );

  /// Records a receipt from [clientId] matched to no invoice (doc 18
  /// §6.7): wholly a client credit, a liability, never income.
  Future<int> recordUnappliedReceipt(
    int clientId, {
    required int amountMinor,
    required String currency,
    required CalendarDate on,
    required DateTime at,
    int? transactionId,
    String? requestId,
  }) => _db.transaction(() async {
    positive(amountMinor, 'amountMinor');
    if (requestId != null) {
      final done = await (_db.select(
        _db.clientCredits,
      )..where((c) => c.requestId.equals(requestId))).getSingleOrNull();
      if (done != null) return done.id;
    }
    if (transactionId != null) {
      await _checkWithinTransaction(transactionId, amountMinor, currency);
    }
    return _credit(
      clientId,
      kind: 'unapplied',
      amountMinor: amountMinor,
      currency: currency,
      on: on,
      at: at,
      transactionId: transactionId,
      requestId: requestId,
    );
  });

  /// Applies [amountMinor] of [clientId]'s credit to issued invoice
  /// [invoiceId], in the invoice's currency: an allocation paid from the
  /// credit, and a matching use of the credit. Refused past the credit or
  /// what is outstanding.
  Future<int> applyClientCredit(
    int invoiceId, {
    required int amountMinor,
    required CalendarDate on,
    required DateTime at,
  }) => _db.transaction(() async {
    positive(amountMinor, 'amountMinor');
    final inv = await _invoice(invoiceId);
    final clientId = inv.clientId;
    if (clientId == null) throw StateError('The invoice has no client');
    if (await creditBalance(clientId, inv.currency) < amountMinor) {
      throw StateError('More than the client has in credit');
    }
    final paid = await allocate(
      invoiceId,
      on: on,
      amountMinor: amountMinor,
      at: at,
    );
    await _credit(
      clientId,
      kind: 'applied',
      amountMinor: -amountMinor,
      currency: inv.currency,
      on: on,
      at: at,
      invoiceId: invoiceId,
      paymentId: paid,
    );
    return paid;
  });

  /// Refunds [amountMinor] of [clientId]'s credit (doc 18 §6.8). A refund
  /// larger than the credit is refused.
  Future<int> refundClientCredit(
    int clientId, {
    required int amountMinor,
    required String currency,
    required CalendarDate on,
    required DateTime at,
    int? transactionId,
  }) => _db.transaction(() async {
    positive(amountMinor, 'amountMinor');
    if (await creditBalance(clientId, currency) < amountMinor) {
      throw StateError('A refund cannot be more than the credit');
    }
    return _credit(
      clientId,
      kind: 'refund',
      amountMinor: -amountMinor,
      currency: currency,
      on: on,
      at: at,
      transactionId: transactionId,
    );
  });

  /// Releases [amountMinor] of [clientId]'s credit to income: exceptional
  /// (policy 4), only with a documented [reason] and the person's explicit
  /// approval at [approvedAt]. Never automatic.
  Future<int> releaseClientCredit(
    int clientId, {
    required int amountMinor,
    required String currency,
    required CalendarDate on,
    required DateTime at,
    required String reason,
    required DateTime approvedAt,
  }) => _db.transaction(() async {
    positive(amountMinor, 'amountMinor');
    if (reason.trim().isEmpty) throw ArgumentError.value(reason, 'reason');
    if (await creditBalance(clientId, currency) < amountMinor) {
      throw StateError('More than the client has in credit');
    }
    return _credit(
      clientId,
      kind: 'release',
      amountMinor: -amountMinor,
      currency: currency,
      on: on,
      at: at,
      reason: reason,
      approvedAt: approvedAt,
    );
  });

  /// The Books for every client credit movement except credit applied to
  /// an invoice, which posts with that invoice (doc 18 §6.7, §6.8).
  Future<InvoiceBooks> creditBooks({int? clientId}) async {
    final base = referenceCurrency;
    final values = await _creditValues(clientId: clientId);
    return postClientCredits([
      for (final c in await creditsOf(clientId: clientId))
        if (c.kind != 'applied')
          PostableCredit(
            id: c.id,
            day: c.onDay,
            kind: c.kind,
            amountMinor: c.amountMinor,
            currency: c.currency,
            linked: c.transactionId != null,
            functionalMinor: values[c.id],
            reversesId: c.reversesId,
          ),
    ], functionalCurrency: base);
  }

  /// The functional value of each credit movement in a currency other
  /// than the functional one, by credit id; absent when it has none.
  ///
  /// An overpayment is valued at its payment's settlement: a third
  /// currency at the rate confirmed with it, the invoice's own currency at
  /// the invoice's accounting rate, as the cash it came with is
  /// (same-currency settlement, doc 16 §5.1). A movement that uses credit
  /// (a refund, a release, credit applied to an invoice) takes its share
  /// of the credit as held so far, per client and currency, so the credit
  /// is never left with a functional balance and no amount (a monetary
  /// item carried at its historical cost until it is used).
  Future<Map<int, int>> _creditValues({int? clientId}) async {
    final base = referenceCurrency;
    final held = <(int, String), (int, int)>{};
    final out = <int, int>{};
    for (final c in await creditsOf(clientId: clientId)) {
      if (c.currency == base) continue;
      final key = (c.clientId, c.currency);
      final (ha, hf) = held[key] ?? (0, 0);
      if (c.reversesId case final r?) {
        if (out[r] case final f?) {
          final original = await (_db.select(
            _db.clientCredits,
          )..where((x) => x.id.equals(r))).getSingle();
          held[key] = (ha - original.amountMinor, hf - f);
          out[c.id] = -f;
        }
        continue;
      }
      int? functional;
      if (c.paymentId != null && c.amountMinor > 0) {
        final p = await (_db.select(
          _db.invoicePayments,
        )..where((r) => r.id.equals(c.paymentId!))).getSingle();
        if (p.receivedCurrency == c.currency) {
          final v = await _thirdCurrencyValue(p, base);
          if (v != null) {
            functional = ratioRound([c.amountMinor, v], [p.receivedMinor]);
          } else {
            final inv = await _invoice(p.invoiceId);
            final id = inv.accountingFxSnapshotId ?? inv.fxSnapshotId;
            if (inv.currency == c.currency && id != null) {
              functional = _at(await _fx(id), c.amountMinor, c.currency, base);
            }
          }
        }
      } else if (c.amountMinor < 0 && ha != 0) {
        functional = c.amountMinor == -ha
            ? -hf
            : ratioRound([c.amountMinor, hf], [ha]);
      }
      if (functional == null) continue;
      out[c.id] = functional;
      held[key] = (ha + c.amountMinor, hf + functional);
    }
    return out;
  }

  /// Payments and their reversals on [invoiceId], oldest first.
  Future<List<InvoicePaymentRecord>> paymentsOf(int invoiceId) =>
      (_db.select(_db.invoicePayments)
            ..where((p) => p.invoiceId.equals(invoiceId))
            ..orderBy([(p) => OrderingTerm.asc(p.id)]))
          .get();

  Future<List<InvoiceWriteOffRecord>> writeOffsOf(int invoiceId) =>
      (_db.select(_db.invoiceWriteOffs)
            ..where((w) => w.invoiceId.equals(invoiceId))
            ..orderBy([(w) => OrderingTerm.asc(w.id)]))
          .get();

  /// Drops draft [invoiceId]: its entries and expenses are free to bill
  /// again; the draft is kept as void, never deleted.
  Future<void> discardDraft(int invoiceId) => _db.transaction(() async {
    final inv = await _invoice(invoiceId);
    if (inv.status != 'draft') throw StateError('Only a draft is discarded');
    await (_db.update(_db.hourEntries)
          ..where((h) => h.invoiceId.equals(invoiceId)))
        .write(const HourEntriesCompanion(invoiceId: Value(null)));
    await _db.customStatement(
      'DELETE FROM expense_allocations WHERE invoice_line_id IN '
      '(SELECT id FROM invoice_lines WHERE invoice_id = ?)',
      [invoiceId],
    );
    await (_db.update(_db.invoices)..where((i) => i.id.equals(invoiceId)))
        .write(const InvoicesCompanion(status: Value('void')));
  });
}

/// Earned vs invoiced vs collected vs outstanding, in one currency.
class BillingPosition {
  const BillingPosition({
    required this.currency,
    required this.earnedMinor,
    required this.invoicedMinor,
    required this.cashReceivedMinor,
    required this.withheldTaxMinor,
    required this.bankChargesMinor,
    required this.outstandingMinor,
    required this.writtenOffMinor,
    this.fxDifferenceReferenceMinor = 0,
  });

  final String currency;

  /// Billable work priced at its snapshots, billed or not (fees only).
  final int earnedMinor;

  /// Issued invoices' totals (fees and reimbursements).
  final int invoicedMinor;

  /// Cash the client paid. Withholding, bank charges and write-offs
  /// settle the receivable but are not cash, so they are not here.
  final int cashReceivedMinor;

  /// Withholding tax credited (a tax asset).
  final int withheldTaxMinor;

  /// Bank charges taken on the way (an expense).
  final int bankChargesMinor;
  final int outstandingMinor;

  /// Bad debt: active write-offs.
  final int writtenOffMinor;

  /// Realised FX gain (positive) or loss, in the reference currency,
  /// not in [currency].
  final int fxDifferenceReferenceMinor;

  /// Cash, withholding and charges: what settled the receivable.
  int get settledMinor =>
      cashReceivedMinor + withheldTaxMinor + bankChargesMinor;
}

final consultingBillingRepositoryProvider =
    Provider<ConsultingBillingRepository>(
      (ref) => ConsultingBillingRepository(ref.watch(appDatabaseProvider)),
    );

/// An inflow that may be an invoice's payment.
class ReceiptCandidate {
  const ReceiptCandidate({
    required this.transactionId,
    required this.on,
    required this.amountMinor,
    required this.currency,
    required this.account,
    this.from,
  });

  final int transactionId;
  final CalendarDate on;
  final int amountMinor;
  final String currency;
  final String account;
  final String? from;
}

/// More allocated from one transaction than it brought in (doc 18 §7.3).
class AllocationExceedsTransaction implements Exception {
  AllocationExceedsTransaction(
    this.transactionId,
    this.amountMinor,
    this.wantedMinor,
  );

  final int transactionId;
  final int amountMinor;
  final int wantedMinor;

  @override
  String toString() =>
      'Transaction $transactionId brought $amountMinor; allocations would '
      'take $wantedMinor';
}

/// A payment that landed in another currency, as recorded (mockup 18 C).
class Settlement {
  const Settlement({
    required this.appliedMinor,
    required this.invoiceCurrency,
    required this.receivedMinor,
    required this.receivedCurrency,
    required this.baseCurrency,
    required this.settlementRate,
    required this.atInvoiceRateMinor,
    required this.inBaseMinor,
    required this.statutoryRate,
    required this.receivedToBaseRate,
  });

  /// What it settles, in the invoice's currency.
  final int appliedMinor;
  final String invoiceCurrency;
  final int receivedMinor;
  final String receivedCurrency;
  final String baseCurrency;

  /// Derived from the amounts, with the figure the person typed if any.
  final FxSnapshotRecord? settlementRate;

  /// [appliedMinor] in [baseCurrency] at the invoice's saved rates.
  final int atInvoiceRateMinor;

  /// What arrived, in [baseCurrency]; null without a rate to get there.
  final int? inBaseMinor;

  /// The statutory (tax) rate recorded beside it, kept apart.
  final FxSnapshotRecord? statutoryRate;

  /// For a third currency: the rate that values it in [baseCurrency].
  final FxSnapshotRecord? receivedToBaseRate;

  /// Realised FX gain (positive) or loss in [baseCurrency].
  int? get gainMinor =>
      inBaseMinor == null ? null : inBaseMinor! - atInvoiceRateMinor;
}
