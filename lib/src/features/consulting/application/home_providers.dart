import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/consulting_billing_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/consulting/billing/invoice_status.dart';
import '../../../domain/time/calendar.dart';
import 'invoice_providers.dart';
import 'reconciliation_providers.dart';

/// Age buckets for what clients owe (mockup 04 B).
enum OwedAge { notDue, upTo30, upTo60, over60 }

/// Consulting Home (mockup 04): what to do next and what is owed, per
/// currency. Amounts in different currencies are never added together.
class ConsultingHomeView {
  const ConsultingHomeView({
    required this.owed,
    required this.late,
    required this.unbilledMinutes,
    required this.recharge,
    required this.unmatched,
    required this.reported,
    this.received = const {},
    this.owedInvoices = const [],
  });

  /// Outstanding by currency, then by age.
  final Map<String, Map<OwedAge, int>> owed;

  /// Overdue invoices, latest first.
  final List<InvoiceRowView> late;

  /// Billable minutes not on any invoice.
  final int unbilledMinutes;

  /// Approved expenses not yet recharged, by currency.
  final Map<String, int> recharge;

  /// Money in not matched to an invoice.
  final int unmatched;

  /// Invoices the client says are paid, still to confirm.
  final int reported;

  /// Received from clients this month, per currency.
  final Map<String, int> received;

  /// The issued invoices behind [owed], each with something still to pay.
  final List<InvoiceRowView> owedInvoices;
}

/// The age bucket an invoice's unpaid part falls in: the one source for
/// Home's Outstanding and the Invoices list's aging bar.
OwedAge owedAgeOf(InvoiceRowView r) {
  final d = r.daysLate;
  if (d == null || d <= 0) return OwedAge.notDue;
  if (d <= 30) return OwedAge.upTo30;
  if (d <= 60) return OwedAge.upTo60;
  return OwedAge.over60;
}

final consultingHomeProvider = FutureProvider<ConsultingHomeView>((ref) async {
  ref.watch(ledgerChangesProvider);
  final repo = ref.watch(consultingBillingRepositoryProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final rows = await ref.watch(invoiceRowsProvider(null).future);
  final recon = await ref.watch(reconciliationProvider.future);
  final owed = <String, Map<OwedAge, int>>{};
  final owedInvoices = <InvoiceRowView>[];
  for (final r in rows) {
    if (r.number == null || r.outstandingMinor <= 0) continue;
    if (r.status == InvoiceStatus.forfeited) continue;
    owedInvoices.add(r);
    final m = owed.putIfAbsent(r.currency, () => {});
    m[owedAgeOf(r)] = (m[owedAgeOf(r)] ?? 0) + r.outstandingMinor;
  }
  final entries = await repo.entries(from: CalendarDate(2000, 1, 1), to: today);
  final recharge = <String, int>{};
  for (final e in await repo.expenses()) {
    if (e.status != 'approved' || !e.eligible) continue;
    if (await repo.expenseInvoice(e.id) != null) continue;
    final c = e.reimbursedCurrency!;
    recharge[c] = (recharge[c] ?? 0) + e.reimbursedMinor!;
  }
  return ConsultingHomeView(
    owed: owed,
    late: [
      for (final r in rows)
        if (r.status == InvoiceStatus.overdue) r,
    ]..sort((a, b) => (b.daysLate ?? 0).compareTo(a.daysLate ?? 0)),
    unbilledMinutes: [
      for (final h in entries)
        if (h.billable && h.invoiceId == null && h.timerStartedAt == null)
          h.minutes,
    ].fold(0, (s, m) => s + m),
    recharge: recharge,
    unmatched: recon.unmatched.length,
    reported: recon.reported.length,
    received: await repo.receivedBetween(today.yearMonth.firstDay, today),
    owedInvoices: owedInvoices,
  );
});

/// Withholding on consulting invoices, waiting for or with its
/// certificate (mockup 04 A, C).
final whtCertificatesProvider = FutureProvider<List<WhtCertificateRow>>((
  ref,
) async {
  ref.watch(ledgerChangesProvider);
  return ref.watch(consultingBillingRepositoryProvider).withholdings();
});

/// Records the certificate number of a withholding.
Future<void> setWhtCertificate(WidgetRef ref, int id, String? number) async {
  await ref
      .read(consultingBillingRepositoryProvider)
      .setWhtCertificate(id, number);
  ref.invalidate(whtCertificatesProvider);
}
