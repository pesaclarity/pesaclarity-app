// The personal and consulting experience screens (doc 10, doc 07, mockups
// 01-09) with synthetic data, so they can be looked at. Not marketing
// screenshots.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/consulting_clients_repository.dart';
import 'package:pesaclarity/src/data/repositories/vendors_repository.dart';
import 'package:pesaclarity/src/domain/consulting/vendor_details.dart';
import 'package:pesaclarity/src/domain/spaces/business_setup.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/consulting/data/import_file_picker.dart';
import 'package:pesaclarity/src/features/consulting/presentation/clients_list_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/import_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/invoices_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/vendors_screen.dart';
import 'package:pesaclarity/src/features/consulting/presentation/work_calendar_screen.dart';
import 'package:pesaclarity/src/features/home/presentation/add_menu.dart';
import 'package:pesaclarity/src/features/spaces/application/business_setup_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';
import 'package:pesaclarity/src/routing/app_shell.dart';

import '../features/balances/balances_harness.dart';
import '../features/consulting/invoices_test.dart' show sampleInvoices;
import '../helpers/test_app.dart';
import 'harness.dart';

Finder _key(String k) => find.byKey(Key(k));

Future<void> _show(WidgetTester tester, String key) async {
  await tester.dragUntilVisible(
    _key(key),
    find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .first,
    const Offset(0, -200),
  );
  await tester.pumpAndSettle();
}

class _Setup extends BusinessSetupController {
  @override
  Future<BusinessSetup> build() async => BusinessSetup(
    sells: BusinessSells.services,
    recordsStartedAt: DateTime.utc(2026, 11),
  );
}

class _Picker implements ImportFilePicker {
  @override
  Future<PickedTable?> pick() async => PickedTable(
    name: 'clients.csv',
    bytes: Uint8List.fromList(
      utf8.encode(
        'Name,Email,KRA PIN\n'
        'Kito Labs,accounts@kito.example,\n'
        'Nyota Ltd,finance@nyota.example,P000000003A\n'
        'Bluebird NGO,,\n'
        ',x@example.com,',
      ),
    ),
  );
}

Future<void> _wait(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 150)),
  );
  await settleFrames(tester);
}

Future<void> _personal(WidgetTester tester, AppDatabase db, String at) async {
  await pumpBalances(
    tester,
    db,
    at,
    theme: shotTheme,
    size: phoneSize,
    ratio: phonePixelRatio,
  );
}

/// Reports one issue from Financial health, leaving Home showing.
Future<void> _report(WidgetTester tester) async {
  await _show(tester, 'needs-you-report');
  await tester.tap(_key('needs-you-report'));
  await settle(tester);
  await tester.enterText(_key('issue-note'), 'Money out looks high');
  // At large text the sheet scrolls; bring the button into view first.
  await tester.ensureVisible(_key('issue-report'));
  await tester.pumpAndSettle();
  await tester.tap(_key('issue-report'));
  await _wait(tester);
  await settle(tester);
}

Widget _consulting(AppDatabase db, DateTime now, Widget home) => ProviderScope(
  overrides: [
    appDatabaseProvider.overrideWithValue(db),
    clockProvider.overrideWithValue(() => now),
    importFilePickerProvider.overrideWithValue(_Picker()),
  ],
  child: shotApp(home),
);

/// [screen] as a consulting space's tab [index], as the app's shell shows it.
Widget _consultingTab(AppDatabase db, DateTime now, Widget screen, int index) =>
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
      child: shotApp(tabShell(screen, tabs: serviceTabs, index: index)),
    );

void main() {
  final now = DateTime.utc(2026, 12, 16, 9);

  // Consulting tabs in the Ledger look: the top bar, then the title.
  screenshot('exp-clients-tab', (tester) async {
    final db = openTestDatabase();
    await sampleInvoices(tester, db, now);
    await tester.pumpWidget(
      _consultingTab(db, now, const ClientsListScreen(asTab: true), 1),
    );
    await _wait(tester);
    await snap(tester);
  });

  screenshot('exp-invoices-tab', (tester) async {
    final db = openTestDatabase();
    await sampleInvoices(tester, db, now);
    await tester.pumpWidget(
      _consultingTab(db, now, const ConsultingInvoicesScreen(asTab: true), 3),
    );
    await _wait(tester);
    await snap(tester);
  });

  screenshot('exp-personal-home', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedScenario(db));
    await _personal(tester, db, AppRoutes.home);
    await snap(tester);
    await _show(tester, 'needs-you-report');
    await snap(tester, variant: 'exp-personal-home-financial-health');
  });

  screenshot('exp-home-open-issue', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedScenario(db));
    await _personal(tester, db, AppRoutes.home);
    await _report(tester);
    await _show(tester, 'home-open-issues');
    // Safe to spend above the banner.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 450));
    await tester.pumpAndSettle();
    await snap(tester);
    // The issue review, opened from the banner.
    await tester.tap(_key('home-open-issues'));
    await settle(tester);
    await snap(tester, variant: 'exp-issue-review');
  });

  screenshot('exp-issue-sheet', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedScenario(db));
    await _personal(tester, db, AppRoutes.home);
    await _show(tester, 'needs-you-report');
    await tester.tap(_key('needs-you-report'));
    await settle(tester);
    await snap(tester);
  });

  screenshot('exp-calculation', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedScenario(db));
    await _personal(tester, db, AppRoutes.calculation);
    await snap(tester);
  });

  screenshot('exp-settings', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() => seedScenario(db));
    await _personal(tester, db, AppRoutes.profile);
    await snap(tester);
    await tester.tap(_key('settings-space-switcher'));
    await settle(tester);
    await snap(tester, variant: 'exp-settings-space-switcher');
  });

  screenshot('exp-consulting-add', (tester) async {
    final db = openTestDatabase();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              const Scaffold(body: Center(child: MainAddButton())),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          activeSpaceProvider.overrideWithValue(
            const Space(
              id: 'b1',
              name: 'Example Consulting',
              kind: SpaceKind.business,
            ),
          ),
          businessSetupProvider.overrideWith(_Setup.new),
        ],
        child: shotRouterApp(router),
      ),
    );
    await settleFrames(tester);
    await tester.tap(_key('home-add'));
    await settleFrames(tester);
    await snap(tester);
  });

  screenshot('exp-clients', (tester) async {
    final db = openTestDatabase();
    await sampleInvoices(tester, db, now);
    await tester.runAsync(() async {
      final repo = ConsultingClientsRepository(db);
      for (final name in ['Bluebird NGO', 'Nyota Ltd', 'Kito Labs']) {
        await repo.createClient(ClientDetails(name: name), at: now);
      }
    });
    await tester.pumpWidget(_consulting(db, now, const ClientsListScreen()));
    await _wait(tester);
    await snap(tester);
  });

  screenshot('exp-vendors', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(() async {
      final repo = VendorsRepository(db);
      final studio = await repo.create(
        const VendorDetails(name: 'Design studio', kraPin: 'P000000002Z'),
        at: now,
      );
      await repo.create(const VendorDetails(name: 'Cloud host'), at: now);
      await repo.create(const VendorDetails(name: 'Co-working space'), at: now);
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
      await repo.linkExpense(e, studio);
    });
    await tester.pumpWidget(_consulting(db, now, const VendorsScreen()));
    await _wait(tester);
    await snap(tester);
  });

  screenshot('exp-import-preview', (tester) async {
    final db = openTestDatabase();
    await tester.runAsync(
      () =>
          ConsultingClientsRepository(db)
              .createClient(const ClientDetails(name: 'Kito Labs'), at: now),
    );
    await tester.pumpWidget(_consulting(db, now, const ImportScreen()));
    await _wait(tester);
    await tester.tap(_key('import-pick'));
    await _wait(tester);
    await snap(tester);
  });

  screenshot('exp-work-calendar-week', (tester) async {
    final db = openTestDatabase();
    final today = CalendarDate.local(now);
    await tester.runAsync(() async {
      final repo = ConsultingBillingRepository(db);
      final kito = await repo.addClient(
        name: 'Kito Labs',
        defaultCurrency: 'EUR',
        at: now,
      );
      final nyota = await repo.addClient(
        name: 'Nyota Ltd',
        defaultCurrency: 'EUR',
        at: now,
      );
      for (final c in [kito, nyota]) {
        await repo.addDayRate(
          clientId: c,
          amountMinor: 60000,
          currency: 'EUR',
          effectiveFrom: CalendarDate(2026, 1, 1),
          at: now,
        );
      }
      for (final (client, day, minutes, task) in [
        (kito, today, 90, 'Review'),
        (kito, today.addDays(-1), 240, 'Workshop'),
        (nyota, today.addDays(-1), 60, 'Call'),
        (nyota, today.addDays(-2), 180, 'Report drafting'),
      ]) {
        await repo.logTime(
          clientId: client,
          date: day,
          minutes: minutes,
          task: task,
          at: now,
        );
      }
      await repo.startTimer(
        clientId: kito,
        task: 'Call',
        at: now.subtract(const Duration(minutes: 20)),
      );
    });
    await tester.pumpWidget(_consulting(db, now, const WorkCalendarScreen()));
    await _wait(tester);
    await snap(tester);
    await tester.tap(_key('calendar-span-day'));
    await _wait(tester);
    await snap(tester, variant: 'exp-work-calendar-day');
    await tester.tap(_key('calendar-span-month'));
    await _wait(tester);
    await snap(tester, variant: 'exp-work-calendar-month');
  });

  screenshot('exp-invoices-filters', (tester) async {
    final db = openTestDatabase();
    await sampleInvoices(tester, db, now);
    await tester.pumpWidget(
      _consulting(db, now, const ConsultingInvoicesScreen()),
    );
    await _wait(tester);
    await tester.tap(_key('invoices-status'));
    await settleFrames(tester);
    await tester.tap(_key('invoices-filter-issued'));
    await settleFrames(tester);
    await snap(tester);
    await tester.tap(_key('invoices-filters'));
    await settleFrames(tester);
    await snap(tester, variant: 'exp-invoices-filter-sheet');
  });
}
