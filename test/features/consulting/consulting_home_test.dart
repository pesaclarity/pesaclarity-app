import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/consulting_home_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';
import 'invoices_test.dart' show sampleInvoices;

// Consulting Home (Ledger): Outstanding with its ages, do next, owed by,
// per currency. Synthetic data.
void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 11, 27, 9);

  setUp(() => db = openTestDatabase());

  Future<void> pump(WidgetTester tester) async {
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
          home: const ConsultingHomeScreen(),
        ),
      ),
    );
    await settleFrames(tester);
    await settleFrames(tester);
  }

  testAppWidgets('empty home says nothing is owed', (tester) async {
    await pump(tester);
    expect(find.text('No client owes you anything.'), findsOneWidget);
    expect(find.text('Nothing to bill'), findsOneWidget);
    expect(find.text('None late'), findsOneWidget);
  });

  testAppWidgets('owed by age in its own currency', (tester) async {
    await sampleInvoices(tester, db, now);
    await pump(tester);
    // The lead figure in whole euros, with the client's line in full.
    expect(find.byKey(const Key('home-owed-EUR')), findsOneWidget);
    expect(find.text('2,760'), findsOneWidget);
    expect(find.text('EUR 2,760.00'), findsOneWidget);
    expect(find.byKey(const Key('home-aging-bar')), findsOneWidget);
    expect(find.text('2 late · oldest 43 days'), findsOneWidget);
    // Tapping Outstanding opens each age with its amount.
    expect(find.text('1 to 30 days late'), findsNothing);
    await tester.tap(find.byKey(const Key('home-outstanding')));
    await settleFrames(tester);
    expect(find.text('1 to 30 days late'), findsOneWidget);
    expect(find.text('EUR 1,320.00'), findsOneWidget);
    expect(find.text('31 to 60 days late'), findsOneWidget);
    expect(find.text('EUR 1,440.00'), findsOneWidget);
  });

  testAppWidgets('WHT certificates missing, then added', (tester) async {
    final (_, oct) = await sampleInvoices(tester, db, now);
    await tester.runAsync(
      () => ConsultingBillingRepository(db).recordPayment(
        oct,
        on: CalendarDate(2026, 11, 20),
        at: now,
        paidMinor: 125400,
        withheldMinor: 6600,
      ),
    );
    await pump(tester);
    expect(find.text('1 missing · 0 received'), findsOneWidget);
    await tester.ensureVisible(find.textContaining('Add number'));
    await tester.tap(find.textContaining('Add number'));
    await settleFrames(tester);
    await tester.enterText(find.byKey(const Key('home-wht-field')), 'C-77');
    await tester.tap(find.byKey(const Key('home-wht-save')));
    await settleFrames(tester);
    await settleFrames(tester);
    expect(find.text('0 missing · 1 received'), findsOneWidget);
  });
}
