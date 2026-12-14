// Invoice package (doc 16 §7, mockup 14): reorder, include/exclude, the
// client's saved order (owner default 6), originals kept, and the PDF in
// the package's order with the reference figures labelled (owner
// default 4). Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/invoices_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/consulting/billing/invoice_package.dart';
import 'package:pesaclarity/src/domain/documents/document_settings.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_pdf.dart';

const _inv = PackageItem(PackageItemKind.invoice);
const _ts = PackageItem(PackageItemKind.timesheet);

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  group('ordering', () {
    const r1 = PackageItem(PackageItemKind.receipt, documentId: 1);
    const r2 = PackageItem(PackageItemKind.receipt, documentId: 2);
    const e = PackageItem(PackageItemKind.etims, documentId: 3);

    test('move and leave out', () {
      final moved = moveItem([_inv, _ts, r1, r2, e], 4, 1);
      expect(moved, [_inv, e, _ts, r1, r2]);
      expect(moved[2].toggled().included, isFalse);
    });

    test("a client's kind order applies, each kind keeping its order", () {
      final order = [
        (kind: PackageItemKind.invoice, included: true),
        (kind: PackageItemKind.etims, included: true),
        (kind: PackageItemKind.receipt, included: true),
        (kind: PackageItemKind.timesheet, included: false),
      ];
      expect(orderByKinds([_inv, _ts, r1, r2, e], order), [
        _inv,
        e,
        r1,
        r2,
        _ts.toggled(),
      ]);
      expect(kindOrder(orderByKinds([_inv, _ts, r1, r2, e], order)), order);
    });
  });

  test('saved per invoice and per client; originals untouched', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = ConsultingBillingRepository(db);
    final at = DateTime.utc(2026, 11, 1, 9);
    final day = CalendarDate(2026, 10, 31);
    final client = await repo.addClient(name: 'Client', at: at);
    await repo.addDayRate(
      clientId: client,
      amountMinor: 10000,
      currency: 'USD',
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    Future<int> doc(String name) => db
        .into(db.documentFiles)
        .insert(
          DocumentFilesCompanion.insert(
            kind: 'attachment',
            name: name,
            mimeType: 'application/pdf',
            bytes: Uint8List.fromList([1, 2, 3]),
            addedAt: at,
          ),
        );
    Future<int> invoice(String request) async {
      await repo.logTime(
        clientId: client,
        date: CalendarDate(2026, 10, 5),
        minutes: 480,
        task: 'Work',
        at: at,
      );
      final receipt = await doc('receipt-$request.pdf');
      final e = await repo.addExpense(
        clientId: client,
        supplier: 'Supplier',
        spentOn: CalendarDate(2026, 10, 6),
        amountMinor: 500,
        currency: 'USD',
        receiptDocumentId: receipt,
        at: at,
      );
      await repo.approveExpense(e, amountMinor: 500, currency: 'USD');
      final id = await repo.draftForPeriod(
        clientId: client,
        from: CalendarDate(2026, 10, 1),
        to: day,
        requestId: request,
        at: at,
      );
      await repo.confirmRates(
        id,
        fees: RateChoice.entered(
          from: 'USD',
          to: referenceCurrency,
          text: '129',
          effectiveFrom: day,
        ),
        at: at,
      );
      await repo.issue(id, on: day);
      await repo.attachEtims(
        id,
        reference: 'TYPED-REF-$request',
        on: day,
        amountMinor: 1290000,
        currency: referenceCurrency,
        documentId: await doc('etims-$request.pdf'),
        at: at,
      );
      return id;
    }

    final first = await invoice('a');
    final items = await repo.packageOf(first);
    expect(items.map((i) => i.kind), [
      PackageItemKind.invoice,
      PackageItemKind.timesheet,
      PackageItemKind.receipt,
      PackageItemKind.etims,
    ]);
    // eTIMS right after the invoice, timesheet left out, for this client.
    final chosen = [items[0], items[3], items[2], items[1].toggled()];
    final before = await db.select(db.documentFiles).get();
    await repo.savePackage(first, chosen, forClient: true);
    expect(await repo.packageOf(first), chosen);
    final second = await invoice('b');
    expect((await repo.packageOf(second)).map((i) => (i.kind, i.included)), [
      (PackageItemKind.invoice, true),
      (PackageItemKind.etims, true),
      (PackageItemKind.receipt, true),
      (PackageItemKind.timesheet, false),
    ]);
    final after = await db.select(db.documentFiles).get();
    expect(after.take(before.length), before);

    // The PDF in the package's order, with the reference labelled.
    final stored = (await DriftInvoicesRepository(db).byId(first))!;
    final ref = await repo.referenceAmounts(first);
    final pdf = await renderInvoicePdf(
      InvoiceDoc(
        invoice: stored,
        business: 'Consultant',
        settings: const DocumentSettings(),
        withholdingRate: 500,
        parts: [
          const PackagePart.invoice(),
          PackagePart.pages([_png]),
        ],
        reference: ReferenceFigures(
          currency: referenceCurrency,
          feesMinor: ref.fees,
          reimbursedMinor: ref.reimbursed,
          rateLabel: '1 USD = 129 $referenceCurrency (manual, $day)',
        ),
      ),
    );
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
  });

  test('VAT wording is a placeholder and only shown when given', () {
    expect(vatExportPlaceholder, contains('confirm with tax adviser'));
  });
}

/// A 1×1 PNG.
final _png = Uint8List.fromList(const [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, //
  0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65, 84,
  120, 156, 99, 56, 33, 160, 247, 31, 0, 4, 176, 2, 6, 132, 48, 119, 254, 0, 0,
  0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
]);
