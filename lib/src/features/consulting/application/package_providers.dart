import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/consulting_billing_repository.dart';
import '../../../data/repositories/documents_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/consulting/billing/billing.dart' show MissingRateError;
import '../../../domain/consulting/billing/invoice_package.dart';
import '../../../domain/time/calendar.dart';
import '../../documents/application/document_providers.dart';
import '../../invoices/application/invoice_providers.dart';
import '../../invoices/application/invoice_sender.dart';

/// One document in the package, with what the screen shows for it.
class PackageRow {
  const PackageRow(this.item, this.name, this.detail);

  final PackageItem item;
  final String name;
  final String detail;
}

/// An attached eTIMS invoice against the fees (mockup 14 B).
class EtimsRow {
  const EtimsRow({
    required this.reference,
    required this.amountMinor,
    required this.currency,
    required this.matched,
  });

  final String reference;
  final int amountMinor;
  final String currency;

  /// `professionalFees`, `reimbursements`, `total` or `none`.
  final String matched;
}

/// The package of an issued invoice (mockup 14): its documents in order,
/// the eTIMS check, and the fees in the reference currency.
class PackageView {
  const PackageView({
    required this.number,
    required this.client,
    required this.rows,
    required this.etims,
    this.feesReferenceMinor,
    this.reimbursedReferenceMinor,
    this.referenceCurrency,
  });

  final String number;
  final String client;
  final List<PackageRow> rows;
  final List<EtimsRow> etims;
  final int? feesReferenceMinor;
  final int? reimbursedReferenceMinor;
  final String? referenceCurrency;
}

final packageProvider = FutureProvider.family<PackageView, int>((
  ref,
  invoiceId,
) async {
  ref.watch(ledgerChangesProvider);
  final repo = ref.watch(consultingBillingRepositoryProvider);
  final inv = await repo.invoice(invoiceId);
  final rows = <PackageRow>[];
  for (final item in await repo.packageOf(invoiceId)) {
    rows.add(switch (item.kind) {
      PackageItemKind.invoice => PackageRow(
        item,
        'Commercial invoice',
        'generated',
      ),
      PackageItemKind.timesheet => PackageRow(
        item,
        'Detailed timesheet',
        'generated',
      ),
      PackageItemKind.receipt ||
      PackageItemKind.etims => PackageRow(item, '', ''),
    });
    if (item.documentId case final id?) {
      final d = await repo.document(id);
      rows[rows.length - 1] = PackageRow(
        item,
        d.name,
        item.kind == PackageItemKind.etims
            ? 'eTIMS invoice · attached, external'
            : d.mimeType == 'application/pdf'
            ? 'PDF'
            : 'Image',
      );
    }
  }
  int? fees;
  int? reimbursed;
  String? currency;
  try {
    final r = await repo.referenceAmounts(invoiceId);
    fees = r.fees;
    reimbursed = r.reimbursed;
    currency = (await repo.fxOf(invoiceId))?.toCurrency ?? inv.currency;
  } on MissingRateError {
    fees = null;
  }
  return PackageView(
    number: inv.number,
    client: inv.client,
    rows: rows,
    etims: [
      for (final e in await repo.etimsOf(invoiceId))
        EtimsRow(
          reference: e.reference,
          amountMinor: e.amountMinor,
          currency: e.currency,
          matched: e.matchedComponent ?? 'none',
        ),
    ],
    feesReferenceMinor: fees,
    reimbursedReferenceMinor: reimbursed,
    referenceCurrency: currency,
  );
});

/// Saving the order and inclusion, attaching eTIMS figures, sharing.
class PackageActions {
  PackageActions(this._ref);
  final Ref _ref;

  ConsultingBillingRepository get _repo =>
      _ref.read(consultingBillingRepositoryProvider);

  Future<void> save(
    int invoiceId,
    List<PackageItem> items, {
    bool forClient = false,
  }) async {
    await _repo.savePackage(invoiceId, items, forClient: forClient);
    _ref.invalidate(packageProvider(invoiceId));
  }

  /// Records an eTIMS invoice issued outside the app by its reference,
  /// date and amount as printed on it. It is evidence: never revenue, and
  /// no eTIMS number or QR is ever made up here.
  Future<void> attachEtims(
    int invoiceId, {
    required String reference,
    required CalendarDate on,
    required int amountMinor,
    required String currency,
  }) async {
    await _repo.attachEtims(
      invoiceId,
      reference: reference,
      on: on,
      amountMinor: amountMinor,
      currency: currency,
      at: _ref.read(clockProvider)(),
    );
    _ref.invalidate(packageProvider(invoiceId));
  }

  /// Keeps picked files, PDFs or photos with the invoice and adds each
  /// to the end of its package (mockup 14 C). Returns how many.
  Future<int> addFiles(int invoiceId, List<PickedDocument> picked) async {
    if (picked.isEmpty) return 0;
    final files = _ref.read(documentsRepositoryProvider);
    final now = _ref.read(clockProvider)();
    final items = await _repo.packageOf(invoiceId);
    for (final p in picked) {
      final id = await files.attach(
        invoiceId,
        name: p.name,
        mimeType: p.mimeType,
        bytes: p.bytes,
        at: now,
      );
      if (!items.any((i) => i.documentId == id)) {
        items.add(PackageItem(PackageItemKind.receipt, documentId: id));
      }
    }
    await save(invoiceId, items);
    return picked.length;
  }

  /// Shares the package as one PDF.
  Future<void> share(int invoiceId) async {
    final views = await _ref.read(invoicesProvider.future);
    final view = views.firstWhere((v) => v.invoice.id == invoiceId);
    await _ref.read(invoiceSenderProvider).sharePackage(view);
  }
}

final packageActionsProvider = Provider<PackageActions>(PackageActions.new);

/// The latest issued consulting invoice drawn with the current template,
/// as A4 PDF bytes (mockup 15 preview); null when none is issued yet.
final templatePreviewProvider = FutureProvider.autoDispose<Uint8List?>((
  ref,
) async {
  final views = await ref.watch(invoicesProvider.future);
  final issued = [
    for (final v in views)
      if (v.invoice.number != 'Draft') v,
  ]..sort((a, b) => b.invoice.issuedOn.compareTo(a.invoice.issuedOn));
  if (issued.isEmpty) return null;
  final sender = ref.read(invoiceSenderProvider);
  return sender.pdf(await sender.docFor(issued.first));
});
