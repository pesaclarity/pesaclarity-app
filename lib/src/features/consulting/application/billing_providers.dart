import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/consulting_billing_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/time/calendar.dart';

/// A client and a period to bill.
typedef BillingPeriod = ({int client, CalendarDate from, CalendarDate to});

/// What a draft for a period would hold (mockup 12 A).
class FoundToBill {
  const FoundToBill({
    required this.billableMinutes,
    required this.entries,
    required this.expenses,
    required this.expensesByCurrency,
    required this.alreadyBilled,
  });

  final int billableMinutes;
  final int entries;

  /// Approved expenses not on an invoice, by their reimbursed currency.
  final int expenses;
  final Map<String, int> expensesByCurrency;

  /// Entries in the period already on an invoice: skipped.
  final int alreadyBilled;
}

final foundToBillProvider = FutureProvider.family<FoundToBill, BillingPeriod>((
  ref,
  p,
) async {
  ref.watch(ledgerChangesProvider);
  final repo = ref.watch(consultingBillingRepositoryProvider);
  final entries = await repo.entries(
    from: p.from,
    to: p.to,
    clientId: p.client,
  );
  final open = [
    for (final h in entries)
      if (h.billable &&
          h.invoiceId == null &&
          h.timerStartedAt == null &&
          h.minutes > 0)
        h,
  ];
  final byCurrency = <String, int>{};
  var count = 0;
  for (final e in await repo.expenses(clientId: p.client)) {
    if (e.status != 'approved' || !e.eligible) continue;
    if (await repo.expenseInvoice(e.id) != null) continue;
    count++;
    final c = e.reimbursedCurrency!;
    byCurrency[c] = (byCurrency[c] ?? 0) + e.reimbursedMinor!;
  }
  return FoundToBill(
    billableMinutes: open.fold(0, (s, h) => s + h.minutes),
    entries: open.length,
    expenses: count,
    expensesByCurrency: byCurrency,
    alreadyBilled: entries.where((h) => h.invoiceId != null).length,
  );
});

/// One line of a draft or issued invoice (mockup 12 B).
class LineView {
  const LineView({
    required this.kind,
    required this.name,
    required this.amountMinor,
    this.minutes,
    this.minutesPerDay,
    this.rateMinor,
  });

  /// `fees` or `cost`.
  final String kind;
  final String name;
  final int amountMinor;
  final int? minutes;
  final int? minutesPerDay;
  final int? rateMinor;
}

/// A supplier original on an invoice's reimbursement line.
class CostView {
  const CostView({
    required this.supplier,
    required this.spentOn,
    required this.amountMinor,
    required this.currency,
  });

  final String supplier;
  final CalendarDate spentOn;
  final int amountMinor;
  final String currency;
}

final invoiceLinesProvider =
    FutureProvider.family<({List<LineView> lines, List<CostView> costs}), int>((
      ref,
      id,
    ) async {
      ref.watch(ledgerChangesProvider);
      final repo = ref.watch(consultingBillingRepositoryProvider);
      return (
        lines: [
          for (final l in await repo.linesOf(id))
            LineView(
              kind: l.kind,
              name: l.name,
              amountMinor: l.amountMinor,
              minutes: l.minutes,
              minutesPerDay: l.minutesPerDay,
              rateMinor: l.rateMinor,
            ),
        ],
        costs: [
          for (final e in await repo.expensesOf(id))
            CostView(
              supplier: e.supplier,
              spentOn: dayOf(e.spentOn),
              amountMinor: e.amountMinor,
              currency: e.currency,
            ),
        ],
      );
    });

/// Builds drafts.
class Billing {
  Billing(this._ref);
  final Ref _ref;

  /// The draft for [p], with KES as the reference; the same draft when
  /// built again for the same client and period.
  Future<int> buildDraft(BillingPeriod p) async {
    final id = await _ref
        .read(consultingBillingRepositoryProvider)
        .draftForPeriod(
          clientId: p.client,
          from: p.from,
          to: p.to,
          requestId: periodRequestId(p),
          at: _ref.read(clockProvider)(),
          reference: 'KES',
        );
    _ref.invalidate(foundToBillProvider);
    return id;
  }
}

/// One request per client and period, so building twice gives one draft.
String periodRequestId(BillingPeriod p) =>
    'period-${p.client}-${dayKey(p.from)}-${dayKey(p.to)}';

final billingActionsProvider = Provider<Billing>(Billing.new);
