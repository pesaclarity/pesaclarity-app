import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/app_database.dart';
import '../../../data/repositories/consulting_billing_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/consulting/billing/invoice_status.dart';
import '../../../domain/time/calendar.dart';

/// A consulting invoice in a list, with its status today.
class InvoiceRowView {
  const InvoiceRowView({
    required this.id,
    required this.number,
    required this.clientName,
    required this.currency,
    required this.totalMinor,
    required this.paidMinor,
    required this.outstandingMinor,
    required this.status,
    this.daysLate,
    this.dueOn,
    this.serviceFrom,
  });

  final int id;
  final String? number;
  final String clientName;
  final String currency;
  final int totalMinor;

  /// Cash, withholding and charges applied so far.
  final int paidMinor;
  final int outstandingMinor;
  final InvoiceStatus status;
  final int? daysLate;
  final CalendarDate? dueOn;
  final CalendarDate? serviceFrom;
}

/// [clientId]'s consulting invoices (all clients for null), newest
/// first, with their status as at today.
final invoiceRowsProvider = FutureProvider.family<List<InvoiceRowView>, int?>((
  ref,
  clientId,
) async {
  ref.watch(ledgerChangesProvider);
  final repo = ref.watch(consultingBillingRepositoryProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final names = <int, String>{
    for (final c in await repo.clients()) c.id: c.name,
  };
  return [
    for (final inv in await repo.consultingInvoices(clientId: clientId))
      await () async {
        final a = await repo.account(inv.id);
        final draft = inv.status == 'draft';
        return InvoiceRowView(
          id: inv.id,
          number: draft ? null : inv.number,
          clientName: names[inv.clientId] ?? inv.client,
          currency: inv.currency,
          totalMinor: a.totalMinor,
          paidMinor: a.paidMinorOn(today),
          outstandingMinor: a.outstandingMinorOn(today),
          status: a.statusOn(today),
          daysLate: a.overdueOn(today)?.daysLate,
          dueOn: draft || inv.dueOn == null
              ? null
              : CalendarDate.local(inv.dueOn!),
          serviceFrom: inv.serviceFrom == null ? null : dayOf(inv.serviceFrom!),
        );
      }(),
  ];
});

/// One invoice's row.
final invoiceRowProvider = FutureProvider.family<InvoiceRowView, int>((
  ref,
  id,
) async {
  final inv = await ref.watch(consultingBillingRepositoryProvider).invoice(id);
  final rows = await ref.watch(invoiceRowsProvider(inv.clientId).future);
  return rows.firstWhere((r) => r.id == id);
});

/// Payments and write-offs on an issued invoice.
class InvoicePayments {
  InvoicePayments(this._ref);
  final Ref _ref;

  ConsultingBillingRepository get _repo =>
      _ref.read(consultingBillingRepositoryProvider);
  DateTime get _now => _ref.read(clockProvider)();

  void _done() => _ref.invalidate(invoiceRowsProvider);

  Future<void> record(
    int invoiceId, {
    required CalendarDate on,
    required int paidMinor,
    int withheldMinor = 0,
    int bankChargeMinor = 0,
    int? transactionId,
    int? receivedMinor,
    String? receivedCurrency,
    String? requestId,
    String? certificate,
  }) async {
    await _repo.recordPayment(
      invoiceId,
      on: on,
      at: _now,
      paidMinor: paidMinor,
      withheldMinor: withheldMinor,
      bankChargeMinor: bankChargeMinor,
      transactionId: transactionId,
      receivedMinor: receivedMinor,
      receivedCurrency: receivedCurrency,
      requestId: requestId,
      certificate: certificate,
    );
    _done();
  }

  /// Writes off what remains, as at [on], with [reason]; reversible.
  Future<void> forfeit(
    int invoiceId, {
    required CalendarDate on,
    required String reason,
  }) async {
    await _repo.forfeit(invoiceId, on: on, reason: reason, at: _now);
    _done();
  }

  /// Reverses every part of one recorded payment on [on].
  Future<void> reversePayment(
    PaymentView payment, {
    required CalendarDate on,
    required String reason,
  }) async {
    await _repo.reversePayment(
      payment.partIds,
      on: on,
      reason: reason,
      at: _now,
    );
    _done();
  }

  /// Reverses write-off [id] on [on]; the receivable comes back.
  Future<void> reverseWriteOff(
    int id, {
    required CalendarDate on,
    required String reason,
  }) async {
    await _repo.reverseWriteOff(id, on: on, reason: reason);
    _done();
  }

  /// Inflows that could be this invoice's payment, nearest [around] first.
  Future<List<ReceiptView>> receipts(int invoiceId, CalendarDate around) async {
    return [
      for (final c in await _repo.receiptCandidates(invoiceId, around: around))
        ReceiptView(
          transactionId: c.transactionId,
          on: c.on,
          amountMinor: c.amountMinor,
          currency: c.currency,
          account: c.account,
          from: c.from,
        ),
    ];
  }
}

/// A bank or M-Pesa inflow offered as a payment's source.
class ReceiptView {
  const ReceiptView({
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

/// One recorded payment: its cash, withholding and charge parts, which
/// together settle [settledMinor] of the invoice.
class PaymentView {
  const PaymentView({
    required this.partIds,
    required this.cashId,
    required this.on,
    required this.cashMinor,
    required this.withheldMinor,
    required this.chargeMinor,
    required this.linked,
    required this.reversed,
    this.receivedMinor,
    this.receivedCurrency,
    this.reversedOn,
    this.reason,
  });

  final List<int> partIds;

  /// The cash part, which carries what landed and its settlement rate.
  final int cashId;
  final CalendarDate on;
  final int cashMinor;
  final int withheldMinor;
  final int chargeMinor;
  final bool linked;
  final bool reversed;
  final int? receivedMinor;
  final String? receivedCurrency;
  final CalendarDate? reversedOn;
  final String? reason;

  int get settledMinor => cashMinor + withheldMinor + chargeMinor;
}

/// A write-off, reversed or not.
class WriteOffView {
  const WriteOffView({
    required this.id,
    required this.on,
    required this.amountMinor,
    required this.reason,
    this.reversedOn,
  });

  final int id;
  final CalendarDate on;
  final int amountMinor;
  final String reason;
  final CalendarDate? reversedOn;
}

class InvoiceHistoryView {
  const InvoiceHistoryView(this.payments, this.writeOffs);
  final List<PaymentView> payments;
  final List<WriteOffView> writeOffs;
}

CalendarDate _day(int key) =>
    CalendarDate(key ~/ 10000, key ~/ 100 % 100, key % 100);

/// [invoiceId]'s payments, grouped as recorded, and write-offs.
final invoiceHistoryProvider = FutureProvider.family<InvoiceHistoryView, int>((
  ref,
  invoiceId,
) async {
  ref.watch(invoiceRowsProvider(null));
  final repo = ref.watch(consultingBillingRepositoryProvider);
  final currency = (await repo.invoice(invoiceId)).currency;
  final rows = await repo.paymentsOf(invoiceId);
  final reversals = {
    for (final r in rows)
      if (r.reversesId != null) r.reversesId!: r,
  };
  final groups = <String, List<InvoicePaymentRecord>>{};
  for (final r in rows.where((r) => r.reversesId == null)) {
    groups
        .putIfAbsent(
          '${r.paidOn.millisecondsSinceEpoch}/${r.createdAt.millisecondsSinceEpoch}',
          () => [],
        )
        .add(r);
  }
  int sum(List<InvoicePaymentRecord> g, String kind) => g
      .where((r) => (r.kind ?? 'payment') == kind)
      .fold(0, (s, r) => s + r.appliedMinor);
  return InvoiceHistoryView(
    [
      for (final g in groups.values)
        () {
          final cash = g.firstWhere(
            (r) => (r.kind ?? 'payment') == 'payment',
            orElse: () => g.first,
          );
          final rev = reversals[g.first.id];
          final foreign = cash.receivedCurrency != currency;
          return PaymentView(
            partIds: [for (final r in g) r.id],
            cashId: cash.id,
            on: CalendarDate.local(g.first.paidOn),
            cashMinor: sum(g, 'payment'),
            withheldMinor: sum(g, 'withheldTax'),
            chargeMinor: sum(g, 'bankCharge'),
            linked: cash.transactionId != null,
            reversed: rev != null,
            reversedOn: rev == null ? null : CalendarDate.local(rev.paidOn),
            reason: rev?.reason,
            receivedMinor: foreign ? cash.receivedMinor : null,
            receivedCurrency: foreign ? cash.receivedCurrency : null,
          );
        }(),
    ],
    [
      for (final w in await repo.writeOffsOf(invoiceId))
        WriteOffView(
          id: w.id,
          on: _day(w.onDay),
          amountMinor: w.amountMinor,
          reason: w.reason,
          reversedOn: w.reversedOn == null ? null : _day(w.reversedOn!),
        ),
    ],
  );
});

/// How payment part [paymentId] settled in another currency (18 C); null
/// when it landed in the invoice's own currency.
final settlementProvider = FutureProvider.family<Settlement?, int>((
  ref,
  paymentId,
) {
  ref.watch(invoiceRowsProvider(null));
  return ref.watch(consultingBillingRepositoryProvider).settlementOf(paymentId);
});

final invoicePaymentsProvider = Provider<InvoicePayments>(InvoicePayments.new);
