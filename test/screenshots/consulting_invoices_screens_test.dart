// Consulting invoices by status, record payment and forfeit (mockup 16)
// with synthetic data, for the accessibility check. Not marketing
// screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_rates_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoices_screen.dart';

import '../features/consulting/invoices_test.dart' show sampleInvoices;
import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  final now = DateTime.utc(2026, 11, 27, 9);
  for (final screen in ['list', 'pay', 'forfeit']) {
    screenshot('consulting-invoices-$screen', (tester) async {
      final db = openTestDatabase();
      final (sep, oct) = await sampleInvoices(tester, db, now);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => now),
          ],
          child: shotApp(
            screen == 'list'
                ? const ConsultingInvoicesScreen()
                : InvoiceRatesScreen(invoiceId: screen == 'pay' ? oct : sep),
          ),
        ),
      );
      await settleFrames(tester);
      if (screen != 'list') {
        final key = Key(screen == 'pay' ? 'invoice-pay' : 'invoice-forfeit');
        await tester.scrollUntilVisible(
          find.byKey(key),
          200,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .first,
        );
        await tester.tap(find.byKey(key));
      }
      await snap(tester);
    });
  }
}
