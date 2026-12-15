import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/consulting/billing/invoice_package.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/package_screen.dart';
import 'package:pesaclarity/src/features/documents/application/document_providers.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';
import 'invoice_rates_test.dart' show draftedSample;
import 'invoices_test.dart' show sampleInvoices;

// Mockup 14: order and include documents, the eTIMS check (evidence only,
// never revenue). Synthetic data.
void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 11, 27, 9);

  setUp(() => db = openTestDatabase());

  Future<void> pump(
    WidgetTester tester,
    int id, {
    DocumentPicker? picker,
  }) async {
    tester.view.physicalSize = const Size(900, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          if (picker != null) documentPickerProvider.overrideWithValue(picker),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: PackageScreen(invoiceId: id),
        ),
      ),
    );
    await settleFrames(tester);
  }

  testAppWidgets('a file and a photo join the end of the package', (
    tester,
  ) async {
    final (_, oct) = await sampleInvoices(tester, db, now);
    await pump(tester, oct, picker: _Picker());
    await tester.ensureVisible(find.byKey(const Key('package-add')));
    await tester.tap(find.byKey(const Key('package-add')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('package-add-files')));
    await settleFrames(tester);
    await tester.ensureVisible(find.byKey(const Key('package-add')));
    await tester.tap(find.byKey(const Key('package-add')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('package-add-photo')));
    await settleFrames(tester);
    await settleFrames(tester);
    expect(find.text('Supplier sample.pdf'), findsOneWidget);
    expect(find.text('Receipt photo.jpg'), findsOneWidget);
    final saved = (await tester.runAsync(
      () => ConsultingBillingRepository(db).packageOf(oct),
    ))!;
    expect(saved.map((i) => i.kind), [
      PackageItemKind.invoice,
      PackageItemKind.timesheet,
      PackageItemKind.receipt,
      PackageItemKind.receipt,
    ]);
  });

  testAppWidgets('reorder, leave out and save the package', (tester) async {
    final (_, oct) = await sampleInvoices(tester, db, now);
    await pump(tester, oct);
    expect(find.text('Commercial invoice'), findsOneWidget);
    await tester.tap(find.byKey(const Key('package-down-0')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('package-include-1')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('package-save')));
    await tester.tap(find.byKey(const Key('package-save')));
    await settleFrames(tester);
    final saved = (await tester.runAsync(
      () => ConsultingBillingRepository(db).packageOf(oct),
    ))!;
    expect(saved.map((i) => i.kind), [
      PackageItemKind.timesheet,
      PackageItemKind.invoice,
    ]);
    expect(saved[1].included, isFalse);
  });

  testAppWidgets('an eTIMS invoice matching the fees adds no revenue', (
    tester,
  ) async {
    final (_, oct) = await draftedSample(tester, db, now);
    await tester.runAsync(() async {
      final repo = ConsultingBillingRepository(db);
      await repo.confirmRates(
        oct,
        fees: RateChoice(
          from: 'EUR',
          to: 'KES',
          rateMicros: 147340000,
          source: RateSource.manual,
          effectiveFrom: CalendarDate(2026, 10, 31),
        ),
        at: now,
      );
      await repo.issue(oct, on: CalendarDate(2026, 10, 31));
    });
    await pump(tester, oct);
    expect(find.text('KES 194,488.80'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('package-add-etims')));
    await tester.tap(find.byKey(const Key('package-add-etims')));
    await settleFrames(tester);
    await tester.enterText(find.byKey(const Key('etims-reference')), 'E-0412');
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('etims-amount')),
        matching: find.byType(TextField),
      ),
      '194488.80',
    );
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('etims-save')));
    await tester.tap(find.byKey(const Key('etims-save')));
    await settleFrames(tester);
    expect(find.textContaining('Matches fees'), findsOneWidget);
    final a = (await tester.runAsync(
      () => ConsultingBillingRepository(db).account(oct),
    ))!;
    expect(a.outstandingMinor, 132000);
  });
}

class _Picker implements DocumentPicker {
  static final _bytes = Uint8List.fromList([1, 2, 3]);

  @override
  Future<List<PickedDocument>> pickDocuments() async => [
    PickedDocument(
      name: 'Supplier sample.pdf',
      mimeType: 'application/pdf',
      bytes: _bytes,
    ),
  ];

  @override
  Future<PickedDocument?> takePhoto() async => PickedDocument(
    name: 'Receipt photo.jpg',
    mimeType: 'image/jpeg',
    bytes: _bytes,
  );

  @override
  Future<PickedDocument?> pickImage() async => null;
}
