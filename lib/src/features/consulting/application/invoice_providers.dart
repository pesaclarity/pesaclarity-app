import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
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
    int? receivedMinor,
    String? receivedCurrency,
  }) async {
    await _repo.recordPayment(
      invoiceId,
      on: on,
      at: _now,
      paidMinor: paidMinor,
      withheldMinor: withheldMinor,
      bankChargeMinor: bankChargeMinor,
      receivedMinor: receivedMinor,
      receivedCurrency: receivedCurrency,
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
}

final invoicePaymentsProvider = Provider<InvoicePayments>(InvoicePayments.new);
