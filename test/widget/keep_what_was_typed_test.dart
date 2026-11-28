import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/app.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/onboarding_repository.dart';
import 'package:pesaclarity/src/features/activity/presentation/add_transaction_sheet.dart';
import 'package:pesaclarity/src/features/backup/application/backup_providers.dart';
import 'package:pesaclarity/src/features/backup/data/key_value_store.dart';
import 'package:pesaclarity/src/routing/app_router.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../features/backup/backup_fakes.dart';
import '../features/balances/balances_harness.dart';
import '../helpers/test_app.dart';

// Forms that lost or wiped what the person typed: an empty "Set the
// balance" that set it to 0, a form sheet closed by a stray tap, and
// backups that waited for ever when their settings did not load.

/// A secure store whose next [failures] reads fail, as a phone's can.
class _FailingStore extends MemoryKeyValueStore {
  _FailingStore(this.failures);

  int failures;

  @override
  Future<String?> read(String key) async {
    if (failures > 0) {
      failures--;
      throw Exception('The key store is locked.');
    }
    return super.read(key);
  }
}

void main() {
  group('Set the balance', () {
    late AppDatabase db;
    late ScenarioAccounts ids;

    setUp(() async {
      db = openTestDatabase();
      ids = await seedScenario(db);
    });

    Future<List<TransactionRecord>> corrections(WidgetTester tester) async =>
        (await tester.runAsync(
          () =>
              (db.select(db.transactions)..where(
                    (t) => t.kind.equalsValue(TransactionKind.correction),
                  ))
                  .get(),
        ))!;

    Future<void> openSheet(WidgetTester tester) async {
      await pumpBalances(tester, db, AppRoutes.balances);
      await tester.tap(find.byKey(Key('balance-account-${ids.cash}')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('account-set-balance')));
      await settle(tester);
    }

    testAppWidgets('with nothing typed, changes nothing', (tester) async {
      await openSheet(tester);
      // Nothing typed is not 0: no correction is offered.
      expect(find.byKey(const Key('set-balance-correction')), findsNothing);

      await tester.tap(find.byKey(const Key('set-balance-save')));
      await settle(tester);
      expect(find.text('Enter an amount, such as 5,000.'), findsOneWidget);
      expect(find.byKey(const Key('set-balance-save')), findsOneWidget);
      expect(await corrections(tester), isEmpty);
    });

    testAppWidgets('0 typed on purpose sets it to 0', (tester) async {
      await openSheet(tester);
      await tester.enterText(find.byKey(const Key('set-balance-amount')), '0');
      await tester.pump();
      expect(find.byKey(const Key('set-balance-correction')), findsOneWidget);

      await tester.tap(find.byKey(const Key('set-balance-save')));
      await settle(tester);
      expect(find.byKey(const Key('set-balance-save')), findsNothing);
      expect((await corrections(tester)).single.balanceAfterMinor, 0);
    });
  });

  group('a form sheet', () {
    Future<void> openAdd(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);
      final db = openTestDatabase();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 19)),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => Center(
                  child: TextButton(
                    onPressed: () => showAddTransactionSheet(context),
                    child: const Text('Open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Add a transaction'), findsOneWidget);
    }

    Future<void> tapAbove(WidgetTester tester) async {
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
    }

    final amount = find.byKey(const Key('add-transaction-amount'));
    final ask = find.text('Discard what you typed?');

    testAppWidgets('with nothing typed, closes with a tap above it', (
      tester,
    ) async {
      await openAdd(tester);
      await tapAbove(tester);
      expect(ask, findsNothing);
      expect(find.text('Add a transaction'), findsNothing);
    });

    testAppWidgets('asks before a tap above it throws away what was typed', (
      tester,
    ) async {
      await openAdd(tester);
      await tester.enterText(amount, '1,250');
      await tester.pump();

      await tapAbove(tester);
      expect(ask, findsOneWidget);
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(find.text('Add a transaction'), findsOneWidget);
      expect(find.text('1,250'), findsOneWidget);

      await tapAbove(tester);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Add a transaction'), findsNothing);
    });

    testAppWidgets('asks before back or a swipe down throw it away', (
      tester,
    ) async {
      await openAdd(tester);
      await tester.enterText(amount, '1,250');
      await tester.pump();

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(ask, findsOneWidget);
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();

      await tester.fling(
        find.text('Add a transaction'),
        const Offset(0, 500),
        2000,
      );
      await tester.pumpAndSettle();
      expect(ask, findsOneWidget);
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(find.text('1,250'), findsOneWidget);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(ask, findsOneWidget);
    });
  });

  testAppWidgets('backups say when their settings do not load, and try '
      'again', (tester) async {
    final store = _FailingStore(1000);
    final db = openTestDatabase();
    await tester.runAsync(() => DriftOnboardingRepository(db).markComplete());
    await pumpApp(
      tester,
      db: db,
      overrides: [
        backupKeyValueStoreProvider.overrideWithValue(store),
        documentStorageProvider.overrideWithValue(FakeDocumentStorage()),
        fileSharerProvider.overrideWithValue(FakeFileSharer()),
        documentPrinterProvider.overrideWithValue(FakeDocumentPrinter()),
      ],
    );
    ProviderScope.containerOf(tester.element(find.byType(PesaClarityApp)))
        .read(appRouterProvider)
        .go(AppRoutes.backup);
    // Not a spinner for good: the error, also while it tries again by
    // itself.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Backup settings could not load.'), findsOneWidget);
    }

    store.failures = 0;
    await tester.tap(find.text('Try again'));
    await settleFrames(tester);
    expect(find.text('Backup settings could not load.'), findsNothing);
    expect(find.text('BACK UP TO'), findsOneWidget);
  });
}
