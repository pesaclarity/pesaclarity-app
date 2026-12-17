// The invoice template (mockup 15) with synthetic data, for the
// accessibility check. Not marketing screenshots.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/documents/document_settings.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_template_screen.dart';
import 'package:pesaclarity/src/features/documents/application/document_providers.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_look.dart';
import 'package:pesaclarity/src/features/invoices/presentation/invoice_look_screen.dart';

import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  final now = DateTime.utc(2026, 11, 27, 9);
  screenshot('consulting-template', (tester) async {
    final db = openTestDatabase();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: shotApp(const InvoiceTemplateScreen()),
      ),
    );
    await settleFrames(tester);
    await snap(tester);
  });

  // Mockup 26. The card's PDF needs the printing plugin, so it stays
  // loading here.
  screenshot('invoice-look', (tester) async {
    final db = openTestDatabase();
    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          invoicePreviewProvider.overrideWith(
            (ref) => Completer<InvoicePreview>().future,
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return shotApp(const InvoiceLookScreen());
          },
        ),
      ),
    );
    await settleFrames(tester);
    await tester.runAsync(
      () => container
          .read(documentSettingsProvider.notifier)
          .save(
            const DocumentSettings(
              invoiceLayout: InvoiceLayout.bold,
              invoiceColour: InvoiceColour.navy,
            ),
          ),
    );
    await settleFrames(tester);
    await snap(tester);
  });
}
