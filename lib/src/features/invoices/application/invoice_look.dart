import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/invoices_repository.dart';
import '../../../domain/documents/document_settings.dart';
import '../../../domain/documents/invoice.dart';
import '../../../domain/hours/hours.dart';
import '../../../domain/time/calendar.dart';
import '../../documents/application/document_providers.dart';
import '../../spaces/application/spaces_providers.dart';
import 'invoice_pdf.dart';
import 'invoice_providers.dart';
import 'invoice_sender.dart';

/// The client on a sample invoice (mockup 26): made up, and said so.
const sampleClient = 'Sample Client Ltd';

/// A made-up invoice with the business's own name, logo, numbering and
/// payment details, to see a look before the first invoice is issued.
/// Its figures add up: 12 hours at 2,500 are the 30,000 in fees.
InvoiceDoc sampleInvoiceDoc({
  required DocumentSettings settings,
  required String business,
  required CalendarDate today,
  Uint8List? logo,
  Uint8List? qr,
}) {
  const rate = 250000;
  final hours = [
    for (final (n, what, project, minutes) in [
      (1, 'Discovery workshop', 'Website revamp', 240),
      (2, 'Wireframes', 'Website revamp', 180),
      (3, 'Data mapping', 'Data migration', 300),
    ])
      HourEntry(
        id: n,
        client: sampleClient,
        project: project,
        what: what,
        day: today.addDays(n - 4),
        minutes: minutes,
        rateMinor: rate,
      ),
  ];
  return InvoiceDoc(
    invoice: StoredInvoice(
      id: 0,
      number: settings.invoiceLabel(business, settings.nextInvoice),
      client: sampleClient,
      issuedOn: today,
      dueOn: today.addDays(settings.dueDays),
      billBy: BillBy.hours,
      hoursDetail: HoursDetail.day,
      timesheet: true,
      withholding: Withholding.none,
      totals: invoiceTotals(
        feesMinor: 3000000,
        costsMinor: 390000,
        withholding: Withholding.none,
        withholdingRate: 0,
      ),
      currency: 'KES',
      lines: const [
        InvoiceLine(
          kind: InvoiceLineKind.fees,
          name: 'Website revamp',
          detail: '7 h',
          amountMinor: 1750000,
        ),
        InvoiceLine(
          kind: InvoiceLineKind.fees,
          name: 'Data migration',
          detail: '5 h',
          amountMinor: 1250000,
        ),
        InvoiceLine(
          kind: InvoiceLineKind.cost,
          name: 'Design software',
          amountMinor: 390000,
        ),
      ],
    ),
    business: business,
    settings: settings,
    withholdingRate: 0,
    hours: hours,
    logo: logo,
    qr: qr,
  );
}

/// An invoice drawn on A4, and whether it is the sample.
typedef InvoicePreview = ({Uint8List pdf, bool sample});

/// The latest issued invoice in the current look, else the sample
/// (mockup 26). Redraws when the look or any document setting changes.
final invoicePreviewProvider = FutureProvider.autoDispose<InvoicePreview>((
  ref,
) async {
  final settings = await ref.watch(documentSettingsProvider.future);
  final views = await ref.watch(invoicesProvider.future);
  final issued = [
    for (final v in views)
      if (v.invoice.number != 'Draft') v,
  ]..sort((a, b) => b.invoice.issuedOn.compareTo(a.invoice.issuedOn));
  final sender = ref.read(invoiceSenderProvider);
  if (issued.isNotEmpty) {
    return (
      pdf: await sender.pdf(await sender.docFor(issued.first)),
      sample: false,
    );
  }
  Future<Uint8List?> image(String kind) async {
    final f = await ref.read(documentFileProvider(kind).future);
    return f != null && f.isImage ? f.bytes : null;
  }

  final doc = sampleInvoiceDoc(
    settings: settings,
    business: settings.nameOr(ref.read(activeSpaceProvider).name),
    today: CalendarDate.today(ref.read(clockProvider)),
    logo: await image(DocumentFileKind.logo),
    qr: await image(DocumentFileKind.mpesaQr),
  );
  return (pdf: await sender.pdf(doc), sample: true);
});
