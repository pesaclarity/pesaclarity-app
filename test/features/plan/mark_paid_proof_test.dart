import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/plan_payments_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/documents/application/document_providers.dart';
import 'package:pesaclarity/src/features/plan/presentation/plan_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';
import 'plan_screen_test.dart' show addBill;

// Mockup 22: one photo or PDF per payment marked paid, kept in the
// encrypted database as a document, viewed and removed. Made-up rent of
// KES 32,000 due 1 December 2026.

final _receipt = PickedDocument(
  name: 'rent-dec-receipt.png',
  mimeType: 'image/png',
  // A 1 x 1 transparent PNG.
  bytes: Uint8List.fromList(const [
    137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, //
    1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73, 68, 65,
    84, 120, 156, 99, 0, 1, 0, 0, 5, 0, 1, 13, 10, 45, 180, 0, 0, 0, 0, 73,
    69, 78, 68, 174, 66, 96, 130,
  ]),
);

class _Picker implements DocumentPicker {
  @override
  Future<PickedDocument?> pickImage() async => _receipt;

  @override
  Future<PickedDocument?> takePhoto() async => _receipt;

  @override
  Future<List<PickedDocument>> pickDocuments() async => [_receipt];
}

void main() {
  final now = DateTime.utc(2026, 12, 5, 9);

  test('one file per payment: attach replaces and deletes the old file; '
      'remove keeps the payment paid', () async {
    final db = openTestDatabase();
    await addBill(db, 'Rent', 'rent', 32000, start: DateTime.utc(2026, 12));
    final rent = (await db.select(db.recurring).getSingle()).id;
    final repo = PlanPaymentsRepository(db, clock: () => now);
    final file = (
      name: 'a.pdf',
      mimeType: 'application/pdf',
      bytes: Uint8List.fromList([37, 80, 68, 70]),
    );
    final id = await repo.markPaid(
      recurringId: rent,
      dueOn: CalendarDate(2026, 12, 1),
      amountMinor: 3200000,
      paidOn: CalendarDate(2026, 12, 1),
      proofText: 'SAMPLE1234 Confirmed. KES 32,000.00 sent',
      proofFile: file,
    );
    final paid = await (db.select(
      db.planPayments,
    )..where((p) => p.id.equals(id))).getSingle();
    expect((await repo.proof(id))!.name, 'a.pdf');
    // The pasted message is kept with the note, not lost.
    expect(paid.note, contains('SAMPLE1234'));

    await repo.attachProof(id, (
      name: 'b.png',
      mimeType: 'image/png',
      bytes: _receipt.bytes,
    ));
    final docs = await db.select(db.documentFiles).get();
    expect(docs.map((d) => d.name), ['b.png']);

    await repo.removeProof(id);
    expect(await db.select(db.documentFiles).get(), isEmpty);
    final after = await (db.select(
      db.planPayments,
    )..where((p) => p.id.equals(id))).getSingle();
    expect(after.proofDocumentId, isNull);
    expect(after.undoneAt, isNull);
    expect(after.amountMinor, 3200000);
  });

  testAppWidgets('attach a receipt when marking paid, view it, then remove '
      'it, at twice the text size (mockup 22)', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(
      () => addBill(db, 'Rent', 'rent', 32000, start: DateTime.utc(2026, 12)),
    );
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          documentPickerProvider.overrideWithValue(_Picker()),
        ],
        child: MaterialApp(theme: AppTheme.light, home: const PlanScreen()),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    // The Plan screen itself overflows a row at twice the text size on a
    // 432-point phone; that is not this sheet's and is recorded in doc 13.
    // Anything the sheet overflows still fails the test.
    tester.takeException();

    Future<void> tap(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }

    final mark = find.text('Mark paid');
    await tester.scrollUntilVisible(mark, 200);
    await tester.pumpAndSettle();
    await tester.tap(mark);
    await tester.pumpAndSettle();
    await tap(find.byKey(const Key('proof-choose')));
    expect(find.text('rent-dec-receipt.png'), findsOneWidget);
    expect(find.textContaining('encrypted with your money data'), findsOne);
    await tap(find.byKey(const Key('proof-view')));
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    await tap(find.byKey(const Key('mark-paid-save')));

    final payment = (await tester.runAsync(
      () => db.select(db.planPayments).getSingle(),
    ))!;
    final doc = (await tester.runAsync(
      () => db.select(db.documentFiles).getSingle(),
    ))!;
    expect(payment.proofDocumentId, doc.id);
    expect(doc.mimeType, 'image/png');
    expect(find.textContaining('proof attached'), findsOneWidget);

    await tap(find.byKey(Key('marked-proof-remove-${payment.id}')));
    expect(find.text('Remove this proof?'), findsOneWidget);
    await tap(find.byKey(const Key('proof-keep')));
    expect(
      (await tester.runAsync(() => db.select(db.documentFiles).get()))!,
      hasLength(1),
    );
    await tap(find.byKey(Key('marked-proof-remove-${payment.id}')));
    await tap(find.byKey(const Key('proof-remove-confirm')));
    expect(
      (await tester.runAsync(() => db.select(db.documentFiles).get()))!,
      isEmpty,
    );
    final still = (await tester.runAsync(
      () => db.select(db.planPayments).getSingle(),
    ))!;
    expect(still.undoneAt, isNull);
    expect(find.byKey(Key('marked-proof-attach-${payment.id}')), findsOne);
  });
}
