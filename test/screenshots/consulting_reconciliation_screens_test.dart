// Payment reconciliation (mockup 08) with synthetic data, for the
// accessibility check. Not marketing screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/reconciliation_screen.dart';

import '../features/consulting/invoices_test.dart' show sampleInvoices;
import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  final now = DateTime.utc(2026, 11, 27, 9);
  screenshot('consulting-reconciliation', (tester) async {
    final db = openTestDatabase();
    final (sep, oct) = await sampleInvoices(tester, db, now);
    await tester.runAsync(() async {
      final repo = ConsultingBillingRepository(db);
      await repo.noteClientReportedPaid(sep, on: CalendarDate(2026, 11, 20));
      await repo.recordPayment(
        oct,
        on: CalendarDate(2026, 11, 25),
        at: now,
        paidMinor: 60000,
      );
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: shotApp(const ReconciliationScreen()),
      ),
    );
    await settleFrames(tester);
    await settleFrames(tester);
    await snap(tester);
  });
}
