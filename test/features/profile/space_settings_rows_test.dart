import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/domain/spaces/business_setup.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/profile/presentation/profile_screen.dart';
import 'package:pesaclarity/src/features/security/application/device_integrity_providers.dart';
import 'package:pesaclarity/src/features/security/data/device_integrity_checker.dart';
import 'package:pesaclarity/src/features/security/data/secure_store.dart';
import 'package:pesaclarity/src/features/security/domain/device_integrity.dart';
import 'package:pesaclarity/src/features/spaces/application/business_setup_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/shared/widgets/ledger.dart';
import 'package:pesaclarity/src/shared/widgets/value_tile.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../../helpers/fake_app_lock.dart';
import '../../helpers/test_app.dart';

class _CleanPhone implements DeviceIntegrityChecker {
  const _CleanPhone();

  @override
  Future<DeviceIntegrityReport> check() async => DeviceIntegrityReport.clean;
}

/// Space settings rows follow the space's kind (settings hierarchy §3,
/// mockup 03). Synthetic spaces only.
void main() {
  Future<List<String>> rows(
    WidgetTester tester,
    SpaceKind kind, {
    BusinessSells? sells,
  }) async {
    final db = openTestDatabase();
    addTearDown(db.close);
    if (sells != null) {
      await tester.runAsync(
        () => DriftAppSettingsRepository(db).writeJson(
          BusinessSetupController.settingsKey,
          BusinessSetup(sells: sells).toJson(),
        ),
      );
    }
    tester.view.physicalSize = const Size(800, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget app(Widget home) => ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        ...appLockOverrides(store: MemorySecureStore()),
        deviceIntegrityCheckerProvider.overrideWithValue(const _CleanPhone()),
        activeSpaceProvider.overrideWithValue(
          Space(id: 'abc123', name: 'Test space', kind: kind),
        ),
      ],
      child: MaterialApp(theme: AppTheme.light, home: home),
    );
    await tester.pumpWidget(app(const ProfileScreen()));
    await settleFrames(tester);
    String? titleOf(Widget row) => switch (row) {
      ListTile(:final Text title) => title.data!,
      ValueTile(:final Text title) => title.data!,
      Semantics(:final ListTile child) => (child.title! as Text).data!,
      _ => null,
    };
    List<Widget> lines() =>
        (tester.widget<ListView>(find.byType(ListView).first).childrenDelegate
                as SliverChildListDelegate)
            .children;
    // The hub's This space group, in order.
    final hub = lines();
    final from = hub.indexWhere(
      (w) => w is LedgerSection && w.title == 'This space',
    );
    final to = hub.indexWhere((w) => w is LedgerSection, from + 1);
    final titles = [for (final w in hub.sublist(from + 1, to)) ?titleOf(w)];
    // Then the rows of Space settings.
    expect(find.byKey(const Key('settings-more-for-space')), findsOneWidget);
    await tester.pumpWidget(app(const SettingsSpaceScreen()));
    await settleFrames(tester);
    return [...titles, '›', for (final w in lines()) ?titleOf(w)];
  }

  testAppWidgets('Personal', (tester) async {
    expect(await rows(tester, SpaceKind.personal), [
      'Accounts',
      'Categories',
      'Payees',
      'Currency',
      'Space settings',
      '›',
      'Income sources',
      'Payday',
      'About you',
      'Spending priorities',
      'Subscriptions',
      'Review settings',
    ]);
  });

  testAppWidgets('Consulting: a business selling services', (tester) async {
    expect(
      await rows(tester, SpaceKind.business, sells: BusinessSells.services),
      [
        'Accounts',
        'Transaction routing',
        'Categories',
        'Payees',
        'Currency',
        'Space settings',
        '›',
        'Billing',
        'Invoices',
        'Subscriptions',
        'Review settings',
      ],
    );
  });

  testAppWidgets('Retail: a business selling products', (tester) async {
    expect(
      await rows(tester, SpaceKind.business, sells: BusinessSells.products),
      [
        'Accounts',
        'Transaction routing',
        'Categories',
        'Payees',
        'Currency',
        'Space settings',
        '›',
        'Sales',
        'Receipts',
        'Business day',
        'Subscriptions',
        'Review settings',
      ],
    );
  });

  testAppWidgets('Balances is not a Settings row', (tester) async {
    final titles = await rows(tester, SpaceKind.personal);
    expect(titles, isNot(contains('Balances')));
  });

  testAppWidgets('no Spending priorities for a business', (tester) async {
    await rows(tester, SpaceKind.business, sells: BusinessSells.services);
    expect(find.text('Spending priorities'), findsNothing);
  });
}
