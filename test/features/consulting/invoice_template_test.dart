import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/documents/document_settings.dart';
import 'package:pesaclarity/src/domain/documents/invoice.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_template_screen.dart';
import 'package:pesaclarity/src/features/documents/application/document_providers.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_look.dart';
import 'package:pesaclarity/src/features/invoices/presentation/invoice_look_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';
import 'invoices_test.dart' show sampleInvoices;

// Mockup 15: terms, note and timesheet layout saved once for every
// invoice. Synthetic data.
void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 11, 27, 9);

  setUp(() => db = openTestDatabase());

  test('template settings survive a save and read', () {
    const s = DocumentSettings(
      dueDays: 30,
      invoiceNote: 'Export of service',
      timesheetSummary: true,
      repeatHeader: false,
    );
    final back = DocumentSettings.fromJson(s.toJson());
    expect(back.dueDays, 30);
    expect(back.invoiceNote, 'Export of service');
    expect(back.timesheetSummary, isTrue);
    expect(back.repeatHeader, isFalse);
    // Older saved settings read with the defaults.
    final old = DocumentSettings.fromJson({'footer': 'x'});
    expect(old.dueDays, 15);
    expect(old.repeatHeader, isTrue);
  });

  testAppWidgets('set terms, note and layout', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              theme: AppTheme.light,
              home: const InvoiceTemplateScreen(),
            );
          },
        ),
      ),
    );
    await settleFrames(tester);
    await tester.enterText(find.byKey(const Key('template-due')), '30');
    await settleFrames(tester);
    await tester.enterText(
      find.byKey(const Key('template-note')),
      'Export of service',
    );
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('template-layout-Summary')));
    await settleFrames(tester);
    final s = (await tester.runAsync(
      () => container.read(documentSettingsProvider.future),
    ))!;
    expect(s.dueDays, 30);
    expect(s.invoiceNote, 'Export of service');
    expect(s.timesheetSummary, isTrue);
  });

  // Mockup 26: before the first invoice, the preview is a sample with the
  // business's own details; after it, the latest issued invoice.
  test('the sample invoice adds up and says it is made up', () {
    final doc = sampleInvoiceDoc(
      settings: const DocumentSettings(business: 'Amina Consulting'),
      business: 'Amina Consulting',
      today: CalendarDate(2026, 11, 27),
    );
    final i = doc.invoice;
    final fees = i.lines.where((l) => l.kind == InvoiceLineKind.fees);
    final costs = i.lines.where((l) => l.kind == InvoiceLineKind.cost);
    expect(fees.fold(0, (n, l) => n + l.amountMinor), i.totals.feesMinor);
    expect(doc.hours.fold(0, (n, h) => n + h.amountMinor), i.totals.feesMinor);
    expect(costs.fold(0, (n, l) => n + l.amountMinor), i.totals.costsMinor);
    expect(i.client, sampleClient);
    expect(i.number, 'AC-INV-0001');
    expect(i.dueOn, CalendarDate(2026, 11, 27).addDays(15));
  });

  testAppWidgets('A4 preview is a sample before the first invoice', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(invoicePreviewProvider, (_, _) {});
    addTearDown(sub.close);
    final p = (await tester.runAsync(
      () => container.read(invoicePreviewProvider.future),
    ))!;
    expect(p.sample, isTrue);
    expect(String.fromCharCodes(p.pdf.take(4)), '%PDF');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [invoicePreviewProvider.overrideWith((ref) async => p)],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const InvoicePreviewScreen(),
        ),
      ),
    );
    await settleFrames(tester);
    expect(find.text('Sample'), findsOneWidget);
    expect(find.text('Client and amounts are made up.'), findsOneWidget);
  });

  testAppWidgets('A4 preview draws the latest issued invoice', (tester) async {
    await sampleInvoices(tester, db, now);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(container.dispose);
    final sub = container.listen(invoicePreviewProvider, (_, _) {});
    addTearDown(sub.close);
    final p = (await tester.runAsync(
      () => container.read(invoicePreviewProvider.future),
    ))!;
    expect(p.sample, isFalse);
    expect(String.fromCharCodes(p.pdf.take(4)), '%PDF');
  });

  testAppWidgets('choose a layout and a colour for every invoice', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          // The card's PDF is drawn elsewhere; here it stays loading.
          invoicePreviewProvider.overrideWith(
            (ref) => Completer<InvoicePreview>().future,
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              theme: AppTheme.light,
              home: const InvoiceLookScreen(),
            );
          },
        ),
      ),
    );
    await settleFrames(tester);
    expect(
      tester.getSemantics(find.byKey(const Key('look-layout-classic'))),
      isSemantics(label: 'Classic', isButton: true, isSelected: true),
    );
    await tester.tap(find.byKey(const Key('look-layout-minimal')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('look-colour-navy')));
    await settleFrames(tester);
    final s = (await tester.runAsync(
      () => container.read(documentSettingsProvider.future),
    ))!;
    expect(s.invoiceLayout, InvoiceLayout.minimal);
    expect(s.invoiceColour, InvoiceColour.navy);
    expect(find.bySemanticsLabel('Minimal'), findsOneWidget);
    expect(find.bySemanticsLabel('Navy'), findsOneWidget);
    semantics.dispose();
  });
}
