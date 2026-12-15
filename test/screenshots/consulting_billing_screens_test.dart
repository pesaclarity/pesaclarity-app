// A new invoice and its draft review (mockup 12) with synthetic data, for
// the accessibility check. Not marketing screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoice_rates_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/new_invoice_screen.dart';

import '../features/consulting/new_invoice_test.dart' show sampleOctober;
import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  final now = DateTime.utc(2026, 11, 2, 9);
  for (final draft in [false, true]) {
    screenshot(draft ? 'consulting-draft' : 'consulting-new-invoice', (
      tester,
    ) async {
      final db = openTestDatabase();
      await sampleOctober(tester, db, now);
      var id = 0;
      if (draft) {
        await tester.runAsync(() async {
          final repo = ConsultingBillingRepository(db);
          id = await repo.draftForPeriod(
            clientId: (await repo.clients()).first.id,
            from: CalendarDate(2026, 10, 1),
            to: CalendarDate(2026, 10, 31),
            requestId: 'shot',
            at: now,
            reference: 'KES',
          );
        });
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => now),
          ],
          child: shotApp(
            draft
                ? InvoiceRatesScreen(invoiceId: id)
                : const NewInvoiceScreen(),
          ),
        ),
      );
      await snap(tester);
    });
  }
}
