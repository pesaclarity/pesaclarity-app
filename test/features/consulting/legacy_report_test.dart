import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/features/consulting/presentation/legacy_report_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';
import 'invoices_test.dart' show sampleInvoices;

// Doc 18 §11: older invoices against consulting ones; a possible
// duplicate is resolved only by the person. Synthetic data.
void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 11, 27, 9);

  setUp(() => db = openTestDatabase());

  testAppWidgets('a possible duplicate is resolved by the person', (
    tester,
  ) async {
    await sampleInvoices(tester, db, now);
    await tester.runAsync(
      () => db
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
          ),
    );
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const LegacyReportScreen(),
        ),
      ),
    );
    await settleFrames(tester);
    await settleFrames(tester);
    expect(find.textContaining('Possible duplicate'), findsOneWidget);
    expect(find.text('Books: both count until you decide'), findsOneWidget);
    await tester.tap(find.text('Same invoice'));
    await settleFrames(tester);
    await settleFrames(tester);
    expect(
      find.text('Books: counted once, through the consulting invoice'),
      findsOneWidget,
    );
    final rows = await tester.runAsync(() => db.select(db.invoices).get());
    expect(rows, hasLength(3)); // Nothing deleted.
  });
}
