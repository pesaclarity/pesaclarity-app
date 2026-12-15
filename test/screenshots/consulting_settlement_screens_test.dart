// A paid consulting invoice's settlement panel (mockup 18 C) with
// synthetic data, for the accessibility check. Not marketing screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_rates_screen.dart';

import '../features/consulting/settlement_test.dart' show settledInvoice;
import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  screenshot('consulting-settlement', (tester) async {
    final db = openTestDatabase();
    final now = DateTime.utc(2026, 11, 27, 9);
    final id = await settledInvoice(tester, db, now);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: shotApp(InvoiceRatesScreen(invoiceId: id)),
      ),
    );
    await snap(tester);
    if (!checkAccessibility) {
      await snapFull(tester, variant: 'consulting-settlement');
    }
  });
}
