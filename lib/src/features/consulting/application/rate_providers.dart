import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/currency/rates_client.dart';
import '../../../data/database/app_database.dart';
import '../../../data/repositories/consulting_billing_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/consulting/billing/fx_choice.dart';
import '../../../domain/time/calendar.dart';
import '../../documents/application/document_providers.dart';

/// A consulting invoice as the rate screens show it.
class InvoiceRatesView {
  const InvoiceRatesView({
    required this.id,
    required this.number,
    required this.status,
    required this.clientId,
    required this.clientName,
    required this.currency,
    required this.reference,
    required this.feesMinor,
    required this.costsMinor,
    required this.feesRate,
    required this.reimbursementRate,
    this.nextNumber,
  });

  /// On a draft, the number issuing today would give.
  final String? nextNumber;

  final int id;

  /// Null on a draft.
  final String? number;
  final String status;
  final int? clientId;
  final String clientName;
  final String currency;

  /// The reference currency (KES); null or equal to [currency] when the
  /// invoice needs no rate.
  final String? reference;
  final int feesMinor;
  final int costsMinor;

  /// The confirmed rates; null before confirmation.
  final RateChoice? feesRate;
  final RateChoice? reimbursementRate;

  bool get isDraft => status == 'draft';
  bool get needsRate => reference != null && reference != currency;
  bool get confirmed => feesRate != null;
}

RateChoice? _choice(FxSnapshotRecord? f) => f == null || f.confirmedAt == null
    ? null
    : RateChoice(
        from: f.fromCurrency,
        to: f.toCurrency,
        rateMicros: f.rateMicros,
        source: RateSource.values.firstWhere(
          (v) => v.name == f.source,
          orElse: () => RateSource.manual,
        ),
        effectiveFrom: dayOf(f.onDay),
      );

/// [invoiceId] with its confirmed rates, if any.
final invoiceRatesProvider = FutureProvider.family<InvoiceRatesView, int>((
  ref,
  invoiceId,
) async {
  ref.watch(ledgerChangesProvider);
  final repo = ref.watch(consultingBillingRepositoryProvider);
  final inv = await repo.invoice(invoiceId);
  final client = inv.clientId == null ? null : await repo.client(inv.clientId!);
  final fees = await repo.fxOf(invoiceId);
  final rid = inv.reimbursementFxSnapshotId;
  final reimbursement = rid == null || rid == inv.fxSnapshotId
      ? null
      : await repo.fxById(rid);
  final feesRate = _choice(fees);
  return InvoiceRatesView(
    id: inv.id,
    number: inv.number,
    status: inv.status,
    clientId: inv.clientId,
    clientName: client?.name ?? '',
    currency: inv.currency,
    reference: inv.referenceCurrency,
    feesMinor: inv.feesMinor,
    costsMinor: inv.costsMinor,
    feesRate: feesRate,
    reimbursementRate: _choice(reimbursement) ?? feesRate,
    nextNumber: inv.status == 'draft'
        ? await repo.nextNumber(CalendarDate.local(ref.watch(clockProvider)()))
        : null,
  );
});

/// The offline rates on offer for [invoiceId] today: client, engagement
/// and last used. Never goes online.
final rateOptionsProvider = FutureProvider.family<RateOptions, int>((
  ref,
  invoiceId,
) {
  final today = CalendarDate.local(ref.watch(clockProvider)());
  return ref
      .watch(consultingBillingRepositoryProvider)
      .rateOptions(invoiceId, on: today);
});

/// Actions on an invoice's rates.
class InvoiceRates {
  InvoiceRates(this._ref);
  final Ref _ref;

  ConsultingBillingRepository get _repo =>
      _ref.read(consultingBillingRepositoryProvider);
  DateTime get _now => _ref.read(clockProvider)();

  /// One online rate for [from]→[to], fetched now because the person
  /// asked. Null when offline or the rate is unknown; never applied.
  Future<RateChoice?> checkOnline(String from, String to) async {
    try {
      final rates = await _ref.read(ratesClientProvider).fetch(from);
      final r = rates?.rate(from, to);
      if (r == null || r <= 0 || !r.isFinite) return null;
      return RateChoice.entered(
        from: from,
        to: to,
        text: r.toStringAsFixed(6),
        source: RateSource.online,
        effectiveFrom: CalendarDate.local(_now),
      );
    } on Object {
      return null;
    }
  }

  /// Confirms the draft's rates; the person ticked "I confirm".
  Future<void> confirm(
    int invoiceId, {
    required RateChoice fees,
    RateChoice? reimbursement,
  }) async {
    await _repo.confirmRates(
      invoiceId,
      fees: fees,
      reimbursement: reimbursement,
      at: _now,
    );
    _ref.invalidate(invoiceRatesProvider(invoiceId));
  }

  /// Keeps [rate] as [clientId]'s agreed rate from today.
  Future<void> saveForClient(int clientId, RateChoice rate) async {
    await _repo.addPreferredRate(
      clientId: clientId,
      from: rate.from,
      to: rate.to,
      rateMicros: rate.rateMicros,
      effectiveFrom: CalendarDate.local(_now),
      at: _now,
    );
  }

  /// Issues the draft today.
  Future<void> issue(int invoiceId) async {
    final settings = await _ref.read(documentSettingsProvider.future);
    await _repo.issue(
      invoiceId,
      on: CalendarDate.local(_now),
      dueDays: settings.dueDays,
    );
    _ref.invalidate(invoiceRatesProvider(invoiceId));
  }
}

final invoiceRatesActionsProvider = Provider<InvoiceRates>(InvoiceRates.new);
