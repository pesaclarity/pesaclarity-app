// Consulting navigation and Plus (decision 3, doc 08 §3 N2-N3; the Ledger
// Plus menu): a consulting space's Plus offers its own actions and never
// the point-of-sale amount screen; a retail space offers Sell first.
// Synthetic spaces only.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/domain/spaces/business_setup.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/home/presentation/add_menu.dart';
import 'package:pesaclarity/src/features/spaces/application/business_setup_providers.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/routing/app_router.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../helpers/test_app.dart';

class _Setup extends BusinessSetupController {
  _Setup(this.sells);

  final BusinessSells sells;

  @override
  Future<BusinessSetup> build() async =>
      BusinessSetup(sells: sells, recordsStartedAt: DateTime.utc(2026, 11));
}

const _ids = {
  'Log time': 'log',
  'Create client': 'client',
  'Create engagement': 'engagement',
  'Create invoice': 'invoice',
  'Record business expense': 'expense',
  'Add milestone': 'milestone',
  'Create vendor': 'vendor',
  'Record payment': 'pay',
};

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());

  Future<void> pump(WidgetTester tester, BusinessSells sells) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              const Scaffold(body: Center(child: MainAddButton())),
        ),
        GoRoute(
          path: AppRoutes.sell,
          builder: (_, _) => const Scaffold(body: Text('POS amount')),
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
          businessSetupProvider.overrideWith(() => _Setup(sells)),
        ],
        child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
      ),
    );
    await settleFrames(tester);
    await tester.tap(find.byKey(const Key('home-add')));
    await settleFrames(tester);
  }

  testAppWidgets('consulting Plus offers its own actions, every one of '
      'the eight under More, and never Sell', (tester) async {
    await pump(tester, BusinessSells.services);
    expect(find.text('POS amount'), findsNothing);
    expect(find.byKey(const Key('plus-menu')), findsOneWidget);
    // Home's first three.
    final tops = [
      for (final id in ['log', 'pay', 'invoice'])
        tester.getTopLeft(find.byKey(Key('plus-$id'))).dy,
    ];
    expect([...tops]..sort(), tops);
    // One group open at a time; together they hold all eight.
    for (final (group, labels) in [
      (
        'Money',
        ['Record payment', 'Create invoice', 'Record business expense'],
      ),
      ('Work', ['Log time', 'Create engagement', 'Add milestone']),
      ('Contacts', ['Create client', 'Create vendor']),
    ]) {
      final row = find.byKey(Key('plus-group-$group'));
      await tester.ensureVisible(row);
      await settleFrames(tester);
      await tester.tap(row);
      await settleFrames(tester);
      for (final label in labels) {
        expect(
          find.descendant(
            of: find.byKey(Key('plus-more-${_ids[label]}')),
            matching: find.text(label),
          ),
          findsOneWidget,
          reason: label,
        );
      }
    }
    expect(find.text('Sell'), findsNothing);
  });

  test('N3: every old consulting path is still a route', () {
    final container = ProviderContainer(
      overrides: [launchGateProvider.overrideWithValue(const AsyncData(true))],
    );
    addTearDown(container.dispose);
    final paths = <String>{};
    void walk(List<RouteBase> routes, String parent) {
      for (final r in routes) {
        var next = parent;
        if (r is GoRoute) {
          next = r.path.startsWith('/')
              ? r.path
              : '${parent == '/' ? '' : parent}/${r.path}';
          paths.add(next);
        }
        walk(r.routes, next);
      }
    }

    walk(container.read(appRouterProvider).configuration.routes, '');
    for (final old in [
      '/stock/consulting/home',
      '/stock/consulting/timesheet',
      '/stock/consulting/expenses',
      '/stock/consulting/invoices',
      '/stock/consulting/client/:id',
      '/stock/consulting/new-invoice',
      '/people/invoices',
      '/money/book',
      '/insights/tax',
      '/insights/overview',
      '/insights/vendors',
    ]) {
      expect(paths, contains(old));
    }
  });

  testAppWidgets('a retail business offers Sell first, and it opens Sell', (
    tester,
  ) async {
    await pump(tester, BusinessSells.products);
    expect(find.text('Log time'), findsNothing);
    final sell = tester.getTopLeft(find.byKey(const Key('plus-sell'))).dy;
    final bought = tester.getTopLeft(find.byKey(const Key('plus-bought'))).dy;
    expect(sell, lessThan(bought));
    await tester.tap(find.byKey(const Key('plus-sell')));
    await settleFrames(tester);
    expect(find.text('POS amount'), findsOneWidget);
  });
}
