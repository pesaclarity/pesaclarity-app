import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/documents/document_settings.dart';
import 'package:pesaclarity/src/features/consulting/application/package_providers.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_template_screen.dart';
import 'package:pesaclarity/src/features/documents/application/document_providers.dart';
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

  testAppWidgets('A4 preview waits for an issued invoice', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const TemplatePreviewScreen(),
        ),
      ),
    );
    await settleFrames(tester);
    await settleFrames(tester);
    expect(find.text('Issue an invoice to preview it on A4.'), findsOneWidget);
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
    final sub = container.listen(templatePreviewProvider, (_, _) {});
    addTearDown(sub.close);
    final pdf = await tester.runAsync(
      () => container.read(templatePreviewProvider.future),
    );
    expect(String.fromCharCodes(pdf!.take(4)), '%PDF');
  });
}
