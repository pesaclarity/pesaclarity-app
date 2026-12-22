// Clients tab (mockup 03 A/B, doc 08 §4 C1-C2): New client with no sale or
// invoice, search, archive and restore. Synthetic data.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/presentation/client_workspace_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/clients_list_screen.dart';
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
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const ClientsListScreen()),
        GoRoute(
          path: '/stock/consulting/client/:id',
          builder: (_, s) => ClientWorkspaceScreen(
            clientId: int.parse(s.pathParameters['id']!),
          ),
        ),
        GoRoute(
          path: '/stock/consulting/client/:id/to-invoice',
          builder: (_, s) => Text('To invoice ${s.pathParameters['id']}'),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await settleFrames(tester);
  }

  Future<void> add(WidgetTester tester, String name, {String? pin}) async {
    await tester.tap(find.byKey(const Key('clients-new')));
    await settleFrames(tester);
    await tester.enterText(find.byKey(const Key('client-form-name')), name);
    if (pin != null) {
      await tester.enterText(find.byKey(const Key('client-form-pin')), pin);
    }
    await tester.tap(find.byKey(const Key('client-form-save')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await settleFrames(tester);
  }

  testAppWidgets('a client with unbilled time offers Prepare invoice', (
    tester,
  ) async {
    late int busy;
    await tester.runAsync(() async {
      final repo = ConsultingBillingRepository(db);
      busy = await repo.addClient(name: 'Northwind Sample', at: now);
      await repo.addClient(name: 'Contoso Sample', at: now);
      await repo.addDayRate(
        clientId: busy,
        amountMinor: 6000,
        currency: 'EUR',
        effectiveFrom: CalendarDate(2026, 1, 1),
        at: now,
      );
      await repo.logTime(
        clientId: busy,
        date: CalendarDate(2026, 11, 20),
        minutes: 450,
        task: 'Advisory',
        at: now,
      );
    });
    await pump(tester);
    expect(find.textContaining('7.5 h unbilled'), findsOneWidget);
    // Only the client with time waiting gets the action.
    expect(find.text('Prepare invoice'), findsOneWidget);

    await tester.tap(find.byKey(Key('client-prepare-$busy')));
    await settleFrames(tester);
    expect(find.text('To invoice $busy'), findsOneWidget);
  });

  testAppWidgets('creates clients, searches, archives and restores', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('No clients yet'), findsOneWidget);
    expect(find.byKey(const Key('clients-empty-new')), findsOneWidget);
    await add(tester, 'Kito Labs', pin: 'P000000000X');
    await add(tester, 'Bluebird NGO');
    expect(find.text('Kito Labs'), findsOneWidget);
    expect(find.text('Bluebird NGO'), findsOneWidget);
    expect(find.text('No work yet'), findsNWidgets(2));

    await tester.enterText(find.byKey(const Key('clients-search')), 'kito');
    await settleFrames(tester);
    expect(find.text('Kito Labs'), findsOneWidget);
    expect(find.text('Bluebird NGO'), findsNothing);
    await tester.enterText(find.byKey(const Key('clients-search')), '');
    await settleFrames(tester);

    // A second client with the same PIN is refused with a merge hint.
    await add(tester, 'Kito Limited', pin: 'P000000000X');
    expect(find.byKey(const Key('client-form-error')), findsOneWidget);
    expect(find.textContaining('merge'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await settleFrames(tester);

    // Archive from the workspace; it leaves the list and can come back.
    await tester.tap(find.text('Bluebird NGO'));
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('client-archive')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await settleFrames(tester);
    await tester.pageBack();
    await settleFrames(tester);
    expect(find.text('Bluebird NGO'), findsNothing);
    expect(find.text('Archived clients (1)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('clients-show-archived')));
    await settleFrames(tester);
    expect(find.text('Bluebird NGO'), findsOneWidget);
    await tester.tap(find.textContaining('Restore'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await settleFrames(tester);
    expect(find.text('No archived clients.'), findsOneWidget);
  });
}
