// The invoice package (mockup 14) with synthetic data, for the
// accessibility check. Not marketing screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/package_screen.dart';

import '../features/consulting/invoice_rates_test.dart' show draftedSample;
import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  final now = DateTime.utc(2026, 11, 27, 9);
  screenshot('consulting-package', (tester) async {
    final db = openTestDatabase();
    final (_, id) = await draftedSample(tester, db, now);
    await tester.runAsync(() async {
      final repo = ConsultingBillingRepository(db);
      await repo.confirmRates(
        id,
        fees: RateChoice(
          from: 'EUR',
          to: 'KES',
          rateMicros: 147340000,
          source: RateSource.manual,
          effectiveFrom: CalendarDate(2026, 10, 31),
        ),
        at: now,
      );
      await repo.issue(id, on: CalendarDate(2026, 10, 31));
      await repo.attachEtims(
        id,
        reference: 'E-0412',
        on: CalendarDate(2026, 11, 2),
        amountMinor: 19448880,
        currency: 'KES',
        at: now,
      );
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: shotApp(PackageScreen(invoiceId: id)),
      ),
    );
    await settleFrames(tester);
    await snap(tester);
  });
}
