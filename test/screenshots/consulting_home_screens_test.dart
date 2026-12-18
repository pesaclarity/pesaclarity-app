// Consulting Home (Ledger) with synthetic data, for the accessibility
// check. Not marketing screenshots.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/consulting_home_screen.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/routing/app_shell.dart';

import '../features/consulting/invoices_test.dart' show sampleInvoices;
import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  final now = DateTime.utc(2026, 11, 27, 9);
  screenshot('consulting-home', (tester) async {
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
        child: shotApp(const ConsultingHomeScreen()),
      ),
    );
    await settleFrames(tester);
    await settleFrames(tester);
    await snap(tester);
  });

  // As the Home tab, under the top bar, with the aging opened.
  screenshot('consulting-home-tab', (tester) async {
    final db = openTestDatabase();
    await sampleInvoices(tester, db, now);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          activeSpaceProvider.overrideWithValue(
            const Space(
              id: 'consult',
              name: 'Amina Consulting',
              kind: SpaceKind.business,
            ),
          ),
        ],
        child: shotApp(
          tabShell(
            const ConsultingHomeScreen(asTab: true),
            tabs: serviceTabs,
            index: 0,
          ),
        ),
      ),
    );
    await settleFrames(tester);
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('home-outstanding')));
    await settleFrames(tester);
    await snap(tester);
  });
}
