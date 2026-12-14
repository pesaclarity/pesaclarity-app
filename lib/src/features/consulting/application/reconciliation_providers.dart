import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/consulting_billing_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/time/calendar.dart';
import 'invoice_providers.dart';

/// One payment on the reconciliation list (mockup 08, doc 18 §7.1).
class MatchView {
  const MatchView({
    required this.paymentId,
    required this.invoiceId,
    required this.invoiceNumber,
    required this.client,
    required this.on,
    required this.receivedMinor,
    required this.currency,
    this.transactionId,
  });

  final int paymentId;
  final int invoiceId;
  final String invoiceNumber;
  final String client;
  final CalendarDate on;
  final int receivedMinor;
  final String currency;
  final int? transactionId;
}

/// A client's credit in one currency (doc 18 §6.7).
class CreditView {
  const CreditView(this.clientId, this.client, this.currency, this.minor);

  final int clientId;
  final String client;
  final String currency;
  final int minor;
}

/// The four states of doc 18 §7.1, and client credits.
class ReconciliationView {
  const ReconciliationView({
    required this.reported,
    required this.awaiting,
    required this.unmatched,
    required this.reconciled,
    required this.credits,
  });

  /// Invoices the client says are paid: unverified, nothing posted.
  final List<InvoiceRowView> reported;

  /// Confirmed payments with no bank or M-Pesa transaction yet.
  final List<MatchView> awaiting;

  /// Money in not matched to any invoice or credit.
  final List<ReceiptView> unmatched;

  /// Payments matched to their transaction.
  final List<MatchView> reconciled;
  final List<CreditView> credits;
}

final reconciliationProvider = FutureProvider<ReconciliationView>((ref) async {
  ref.watch(ledgerChangesProvider);
  final repo = ref.watch(consultingBillingRepositoryProvider);
  final rows = await ref.watch(invoiceRowsProvider(null).future);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final reported = <InvoiceRowView>[];
  for (final r in rows) {
    if (r.outstandingMinor <= 0) continue;
    final inv = await repo.invoice(r.id);
    if (inv.clientReportedPaidOn != null) reported.add(r);
  }
  final awaiting = <MatchView>[];
  final reconciled = <MatchView>[];
  for (final (p, inv) in await repo.livePayments()) {
    final v = MatchView(
      paymentId: p.id,
      invoiceId: inv.id,
      invoiceNumber: inv.number,
      client: inv.client,
      on: CalendarDate.local(p.paidOn),
      receivedMinor: p.receivedMinor,
      currency: p.receivedCurrency,
      transactionId: p.transactionId,
    );
    (p.transactionId == null ? awaiting : reconciled).add(v);
  }
  final seen = <int>{};
  final unmatched = <ReceiptView>[];
  for (final r in rows) {
    if (r.outstandingMinor <= 0) continue;
    for (final c in await repo.receiptCandidates(r.id, around: today)) {
      if (!seen.add(c.transactionId)) continue;
      unmatched.add(
        ReceiptView(
          transactionId: c.transactionId,
          on: c.on,
          amountMinor: c.amountMinor,
          currency: c.currency,
          account: c.account,
          from: c.from,
        ),
      );
    }
  }
  final balances = <(int, String), int>{};
  for (final c in await repo.creditsOf()) {
    final k = (c.clientId, c.currency);
    balances[k] = (balances[k] ?? 0) + c.amountMinor;
  }
  final credits = <CreditView>[];
  for (final MapEntry(key: (id, currency), :value) in balances.entries) {
    if (value == 0) continue;
    credits.add(CreditView(id, (await repo.client(id)).name, currency, value));
  }
  return ReconciliationView(
    reported: reported,
    awaiting: awaiting,
    unmatched: unmatched,
    reconciled: reconciled,
    credits: credits,
  );
});

/// Matching, undoing and client-credit actions; each refreshes the list.
class Reconciling {
  Reconciling(this._ref);
  final Ref _ref;

  ConsultingBillingRepository get _repo =>
      _ref.read(consultingBillingRepositoryProvider);
  DateTime get _now => _ref.read(clockProvider)();

  void _done() {
    _ref
      ..invalidate(invoiceRowsProvider)
      ..invalidate(reconciliationProvider);
  }

  Future<void> match(MatchView p, int transactionId) async {
    await _repo.matchPayment(
      p.paymentId,
      transactionId: transactionId,
      at: _now,
    );
    _done();
  }

  /// Undoes a match: a reversal with a reason, never a delete.
  Future<void> undo(
    MatchView p, {
    required CalendarDate on,
    required String reason,
  }) async {
    await _repo.reversePayment([p.paymentId], on: on, reason: reason, at: _now);
    _done();
  }

  /// Clients to keep money in for: (id, name).
  Future<List<(int, String)>> clients() async => [
    for (final c in await _repo.clients()) (c.id, c.name),
  ];

  /// Keeps money in matched to no invoice as [clientId]'s credit.
  Future<void> keepAsCredit(ReceiptView r, int clientId) async {
    await _repo.recordUnappliedReceipt(
      clientId,
      amountMinor: r.amountMinor,
      currency: r.currency,
      on: r.on,
      at: _now,
      transactionId: r.transactionId,
    );
    _done();
  }

  Future<void> refund(CreditView c, int minor) async {
    await _repo.refundClientCredit(
      c.clientId,
      amountMinor: minor,
      currency: c.currency,
      on: CalendarDate.local(_now),
      at: _now,
    );
    _done();
  }

  /// Releases credit to income: only with a reason the person confirms.
  Future<void> release(
    CreditView c,
    int minor, {
    required CalendarDate on,
    required String reason,
  }) async {
    await _repo.releaseClientCredit(
      c.clientId,
      amountMinor: minor,
      currency: c.currency,
      on: on,
      at: _now,
      reason: reason,
      approvedAt: _now,
    );
    _done();
  }
}

final reconcilingProvider = Provider<Reconciling>(Reconciling.new);
