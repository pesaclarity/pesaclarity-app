// Client workspace, merge review, engagement and time to invoice
// (mockups 05-07) with synthetic data, for the accessibility check. Not
// marketing screenshots.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/retainer_schedules_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/client_workspace_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/engagement_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/legacy_report_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/time_to_invoice_screen.dart';

import '../features/consulting/invoices_test.dart' show sampleInvoices;
import '../helpers/test_app.dart';
import 'harness.dart';

void main() {
  final now = DateTime.utc(2026, 11, 27, 9);
  final screens = <String, Widget>{
    'consulting-client': const ClientWorkspaceScreen(clientId: 1),
    'consulting-merge': const MergeReviewScreen(keptId: 1, mergedId: 2),
    'consulting-engagement': const EngagementScreen(engagementId: 1),
    'consulting-to-invoice': const TimeToInvoiceScreen(clientId: 1),
    'consulting-legacy': const LegacyReportScreen(),
  };
  for (final MapEntry(key: name, value: screen) in screens.entries) {
    screenshot(name, (tester) async {
      final db = openTestDatabase();
      await sampleInvoices(tester, db, now);
      await tester.runAsync(() async {
        final repo = ConsultingBillingRepository(db);
        await repo.addClient(name: 'Northwind Sample Limited', at: now);
        await repo.logTime(
          clientId: 1,
          date: CalendarDate(2026, 11, 3),
          minutes: 270,
          task: 'Report drafting',
          at: now,
        );
        await db
            .into(db.invoices)
            .insert(
              InvoicesCompanion.insert(
                number: 'INV-2026-001',
                client: 'Northwind Sample',
                issuedOn: now,
                billBy: 'hours',
                hoursDetail: 'day',
                withholding: 'none',
                feesMinor: 144000,
                feesShownMinor: 144000,
                createdAt: now,
              ),
            );
        await db
            .into(db.engagements)
            .insert(
              EngagementsCompanion.insert(
                client: 'Northwind Sample',
                name: 'Supply review',
                currency: 'EUR',
                quoteMinor: 500000,
                createdAt: now,
                clientId: const Value(1),
              ),
            );
        // Mockup 06 C: a retainer, one month invoiced.
        final retainer = RetainerSchedulesRepository(db);
        await retainer.plan(
          1,
          from: YearMonth(2026, 11),
          months: 3,
          amountMinor: 150000,
          currency: 'EUR',
        );
        await retainer.linkInvoice(1, '2026-11', 1);
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => now),
          ],
          child: shotApp(screen),
        ),
      );
      await settleFrames(tester);
      await settleFrames(tester);
      await snap(tester);
      if (!checkAccessibility && name == 'consulting-engagement') {
        await snapFull(tester, variant: 'consulting-engagement-full');
      }
    });
  }
}
