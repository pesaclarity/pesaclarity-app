// Vendors (doc 07 V1): New vendor, edit, archive and restore, with what
// linked expenses came to. Synthetic data.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/consulting_clients_repository.dart';
import 'package:pesaclarity/src/data/repositories/vendors_repository.dart';
import 'package:pesaclarity/src/domain/consulting/vendor_details.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/vendors_screen.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 12, 1, 9);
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
        child: MaterialApp(theme: AppTheme.light, home: const VendorsScreen()),
      ),
    );
    await settleFrames(tester);
  }

  Future<void> wait(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await settleFrames(tester);
  }

  testAppWidgets('V1: new vendor with a kind, then edit and archive', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('No vendors yet.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('vendors-new')));
    await settleFrames(tester);
    expect(find.text('Create vendor'), findsWidgets);
    await tester.enterText(
      find.byKey(const Key('vendor-form-name')),
      'Cloud host',
    );
    await tester.tap(find.byKey(const Key('vendor-form-kind-cloud')));
    await tester.tap(find.byKey(const Key('vendor-form-save')));
    await wait(tester);
    final [v] = (await tester.runAsync(() => VendorsRepository(db).all()))!;
    expect(v.kind, 'cloud');
    expect(find.text('Cloud host'), findsOneWidget);
    expect(find.text('Cloud · No expenses linked'), findsOneWidget);

    await tester.tap(find.byKey(Key('vendor-row-${v.id}')));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('vendor-form-archive')));
    await wait(tester);
    expect(find.text('No vendors yet.'), findsOneWidget);
    expect(find.text('Archived vendors (1)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('vendors-show-archived')));
    await wait(tester);
    await tester.tap(find.byKey(Key('vendor-restore-${v.id}')));
    await wait(tester);
    await tester.tap(find.byKey(const Key('vendors-show-archived')));
    await wait(tester);
    expect(find.text('Cloud host'), findsOneWidget);
  });

  testAppWidgets('V1: a linked expense shows on the vendor; a repeated PIN '
      'is refused in the form', (tester) async {
    await tester.runAsync(() async {
      final repo = VendorsRepository(db);
      final vendor = await repo.create(
        const VendorDetails(name: 'Design studio', kraPin: 'P000000002Z'),
        at: now,
      );
      final client = await ConsultingClientsRepository(db)
          .createClient(const ClientDetails(name: 'Kito Labs'), at: now);
      final e = await ConsultingBillingRepository(db).addExpense(
        clientId: client,
        supplier: 'Design studio',
        spentOn: CalendarDate(2026, 11, 3),
        amountMinor: 1250000,
        currency: 'KES',
        at: now,
      );
      await repo.linkExpense(e, vendor);
    });
    await pump(tester);
    expect(find.textContaining('12,500.00'), findsOneWidget);
    await tester.tap(find.byKey(const Key('vendors-new')));
    await settleFrames(tester);
    await tester.enterText(find.byKey(const Key('vendor-form-name')), 'Other');
    await tester.enterText(
      find.byKey(const Key('vendor-form-pin')),
      'P000000002Z',
    );
    await tester.tap(find.byKey(const Key('vendor-form-save')));
    await wait(tester);
    expect(find.text('PIN already on Design studio'), findsOneWidget);
  });
}
