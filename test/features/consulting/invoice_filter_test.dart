// Invoice list filters (mockup 07, doc 08 §7 X1): status, client,
// currency, period and search narrow the list; totals stay per currency.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/consulting/billing/invoice_status.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/application/invoice_filter.dart';
import 'package:pesaclarity/src/features/consulting/application/invoice_providers.dart';

InvoiceRowView _r(
  int id,
  String client,
  String currency,
  int total,
  InvoiceStatus status, {
  int paid = 0,
  CalendarDate? service,
}) => InvoiceRowView(
  id: id,
  number: 'INV-$id',
  clientName: client,
  currency: currency,
  totalMinor: total,
  paidMinor: paid,
  outstandingMinor: total - paid,
  status: status,
  serviceFrom: service,
);

void main() {
  final today = CalendarDate(2026, 12, 16);
  final rows = [
    _r(
      1,
      'Acme Ltd',
      'EUR',
      384000,
      InvoiceStatus.issued,
      service: CalendarDate(2026, 12, 1),
    ),
    _r(
      2,
      'Acme Ltd',
      'EUR',
      100000,
      InvoiceStatus.paid,
      paid: 100000,
      service: CalendarDate(2026, 10, 1),
    ),
    _r(
      3,
      'Bluebird NGO',
      'KES',
      4000000,
      InvoiceStatus.overdue,
      service: CalendarDate(2026, 3, 1),
    ),
    _r(
      4,
      'Bluebird NGO',
      'KES',
      2000000,
      InvoiceStatus.forfeited,
      paid: 500000,
      service: CalendarDate(2025, 11, 1),
    ),
  ];
  List<int> ids(InvoiceFilter f) => [
    for (final r in f.apply(rows, today)) r.id,
  ];

  test('each filter narrows, and they combine', () {
    expect(ids(const InvoiceFilter()), [1, 2, 3, 4]);
    expect(ids(const InvoiceFilter(status: InvoiceStatus.overdue)), [3]);
    expect(ids(const InvoiceFilter(client: 'Acme Ltd')), [1, 2]);
    expect(ids(const InvoiceFilter(currency: 'KES')), [3, 4]);
    expect(ids(const InvoiceFilter(period: InvoicePeriod.thisMonth)), [1]);
    expect(ids(const InvoiceFilter(period: InvoicePeriod.last3Months)), [1, 2]);
    expect(ids(const InvoiceFilter(period: InvoicePeriod.thisYear)), [1, 2, 3]);
    expect(ids(const InvoiceFilter(query: 'blue')), [3, 4]);
    expect(ids(const InvoiceFilter(query: 'inv-2')), [2]);
    expect(
      ids(const InvoiceFilter(client: 'Acme Ltd', status: InvoiceStatus.paid)),
      [2],
    );
  });

  test('totals are per currency and never summed across them', () {
    final t = invoiceTotals(rows);
    expect(t.keys, unorderedEquals(['EUR', 'KES']));
    expect(t['EUR']!.totalMinor, 484000);
    expect(t['EUR']!.outstandingMinor, 384000);
    expect(t['KES']!.totalMinor, 6000000);
    // A write-off owes nothing.
    expect(t['KES']!.outstandingMinor, 4000000);
  });
}
