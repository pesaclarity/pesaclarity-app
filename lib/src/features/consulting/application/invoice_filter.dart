import '../../../domain/consulting/billing/invoice_status.dart';
import '../../../domain/time/calendar.dart';
import 'invoice_providers.dart';

/// Which invoices the Invoices tab shows (mockup 07).
enum InvoicePeriod { all, thisMonth, last3Months, thisYear }

/// Status, client, currency, period and search on the billing-engine
/// invoice list. Immutable; every field narrows the list.
class InvoiceFilter {
  const InvoiceFilter({
    this.status,
    this.client,
    this.currency,
    this.period = InvoicePeriod.all,
    this.query = '',
  });

  final InvoiceStatus? status;
  final String? client;
  final String? currency;
  final InvoicePeriod period;
  final String query;

  bool get narrowed =>
      client != null || currency != null || period != InvoicePeriod.all;

  InvoiceFilter copyWith({
    InvoiceStatus? Function()? status,
    String? Function()? client,
    String? Function()? currency,
    InvoicePeriod? period,
    String? query,
  }) => InvoiceFilter(
    status: status == null ? this.status : status(),
    client: client == null ? this.client : client(),
    currency: currency == null ? this.currency : currency(),
    period: period ?? this.period,
    query: query ?? this.query,
  );

  /// The invoice's day for the period: its service month, else its due
  /// day. Drafts with neither are in every period.
  static CalendarDate? _day(InvoiceRowView r) => r.serviceFrom ?? r.dueOn;

  bool _inPeriod(InvoiceRowView r, CalendarDate today) {
    final d = _day(r);
    if (period == InvoicePeriod.all || d == null) return true;
    final first = switch (period) {
      InvoicePeriod.thisMonth => today.yearMonth.firstDay,
      InvoicePeriod.last3Months => YearMonth(
        today.month <= 2 ? today.year - 1 : today.year,
        (today.month + 9) % 12 + 1,
      ).firstDay,
      InvoicePeriod.thisYear => CalendarDate(today.year, 1, 1),
      InvoicePeriod.all => d,
    };
    return !d.isBefore(first) && !d.isAfter(today.yearMonth.lastDay);
  }

  /// [rows] that pass every part of this filter, in their order.
  List<InvoiceRowView> apply(List<InvoiceRowView> rows, CalendarDate today) {
    final q = query.trim().toLowerCase();
    return [
      for (final r in rows)
        if ((status == null || r.status == status) &&
            (client == null || r.clientName == client) &&
            (currency == null || r.currency == currency) &&
            _inPeriod(r, today) &&
            (q.isEmpty ||
                r.clientName.toLowerCase().contains(q) ||
                (r.number?.toLowerCase().contains(q) ?? false)))
          r,
    ];
  }
}

/// Invoiced and outstanding per currency for [rows]; never summed across
/// currencies. Forfeited invoices count as invoiced but owe nothing.
Map<String, ({int totalMinor, int outstandingMinor})> invoiceTotals(
  Iterable<InvoiceRowView> rows,
) {
  final out = <String, ({int totalMinor, int outstandingMinor})>{};
  for (final r in rows) {
    if (r.number == null) continue;
    final t = out[r.currency] ?? (totalMinor: 0, outstandingMinor: 0);
    out[r.currency] = (
      totalMinor: t.totalMinor + r.totalMinor,
      outstandingMinor:
          t.outstandingMinor +
          (r.status == InvoiceStatus.forfeited ? 0 : r.outstandingMinor),
    );
  }
  return out;
}
