// Recently deleted transactions: what was deleted by hand in the open
// space, kept 30 days, put back as it was (decision 0036). Synthetic names
// and numbers only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/features/activity/presentation/recently_deleted_screen.dart';
import 'package:pesaclarity/src/features/spaces/application/spaces_providers.dart';
import 'package:pesaclarity/src/theme/app_theme.dart';

import '../helpers/test_app.dart';

/// Thursday 19 November 2026, 09:30 in Nairobi.
DateTime _now() => DateTime.utc(2026, 11, 19, 6, 30);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }
}

void main() {
  testAppWidgets('lists what was deleted, with when it goes, and Restore '
      'puts it back with its id', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = openTestDatabase();
    final id = (await tester.runAsync(() async {
      final cash = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Cash',
              type: AccountType.cash,
              openingDate: DateTime.utc(2026, 9),
            ),
          );
      final transactions = DriftTransactionsRepository(db);
      final id = await transactions.add(
        TransactionsCompanion.insert(
          accountId: cash,
          occurredAt: DateTime.utc(2026, 11, 18, 5, 15),
          amountMinor: 50000,
          direction: TransactionDirection.outflow,
          source: TransactionSource.manual,
          counterpartyName: const Value('Mama Mboga'),
        ),
      );
      await TransactionEdits(db, transactions, clock: _now).delete(id);
      return id;
    }))!;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(_now),
          activeSpaceProvider.overrideWithValue(Space.personal),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const RecentlyDeletedTransactionsScreen(),
        ),
      ),
    );
    await _settle(tester);

    // Changed for Phase 1, screen 4 (D-14): days left, chosen with a
    // checkbox, and Restore N for one or several.
    expect(find.text('Deleted transactions'), findsOneWidget);
    expect(find.text('Mama Mboga'), findsOneWidget);
    expect(find.text('-500'), findsOneWidget);
    expect(find.text('30 days left'), findsOneWidget);

    await tester.tap(find.byKey(Key('deleted-$id')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('deleted-restore')));
    await _settle(tester);
    expect(find.text('1 restored'), findsOneWidget);
    // A note from the theme, as every note is.
    expect(
      tester.widget<SnackBar>(find.byType(SnackBar)).backgroundColor,
      isNull,
    );
    expect(find.byKey(Key('deleted-$id')), findsNothing);
    final back = await tester.runAsync(
      () => (db.select(
        db.transactions,
      )..where((t) => t.id.equals(id))).getSingleOrNull(),
    );
    expect(back!.counterpartyName, 'Mama Mboga');
  });
  testAppWidgets('screen 4: an own move shows once as both sides; a copy '
      'read in since is flagged; Restore 2 brings back both sides and '
      'keeps the copy', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = openTestDatabase();
    final ids = (await tester.runAsync(() async {
      Future<int> account(String name, AccountType type) => db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: name,
              type: type,
              openingDate: DateTime.utc(2026, 9),
            ),
          );
      final mpesa = await account('M-Pesa', AccountType.mpesa);
      final bank = await account('Bank', AccountType.bank);
      final transactions = DriftTransactionsRepository(db);
      final edits = TransactionEdits(db, transactions, clock: _now);
      Future<int> add(
        int accountId,
        int amount,
        TransactionDirection direction, {
        String? name,
        String? hash,
        String? code,
      }) => transactions.add(
        TransactionsCompanion.insert(
          accountId: accountId,
          occurredAt: DateTime.utc(2026, 11, 10, 9),
          amountMinor: amount,
          direction: direction,
          source: hash == null
              ? TransactionSource.manual
              : TransactionSource.sms,
          counterpartyName: Value(name),
          messageHash: Value(hash),
          receiptNo: Value(code),
        ),
      );
      final out = await add(
        mpesa,
        500000,
        TransactionDirection.outflow,
        name: 'To Bank',
      );
      final into = await add(bank, 500000, TransactionDirection.inflow);
      await transactions.match(out, into);
      await edits.delete(out, otherSide: true);
      final salary = await add(
        mpesa,
        8500000,
        TransactionDirection.inflow,
        name: 'Salary',
        hash: 'made-up-hash-s',
        code: 'TLS0000001',
      );
      await edits.delete(salary);
      // The same message read in again since, as a new row.
      await db.customStatement(
        'DELETE FROM tombstones WHERE transaction_id = ?',
        [salary],
      );
      final copy = await add(
        mpesa,
        8500000,
        TransactionDirection.inflow,
        name: 'Salary',
        hash: 'made-up-hash-s',
        code: 'TLS0000001',
      );
      return (out: out, into: into, salary: salary, copy: copy);
    }))!;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(_now),
          activeSpaceProvider.overrideWithValue(Space.personal),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const RecentlyDeletedTransactionsScreen(),
        ),
      ),
    );
    await _settle(tester);

    expect(find.byType(CheckboxListTile), findsNWidgets(2));
    expect(find.text('30 days left · Both sides'), findsOneWidget);
    expect(
      find.text(
        '30 days left · A copy was imported since: restoring keeps one',
      ),
      findsOneWidget,
    );
    expect(find.text('Delete now'), findsOneWidget);

    await tester.tap(find.byKey(Key('deleted-${ids.out}')));
    await tester.tap(find.byKey(Key('deleted-${ids.salary}')));
    await tester.pump();
    expect(find.text('Restore 2'), findsOneWidget);
    expect(find.text('Delete 2 now'), findsOneWidget);
    await tester.tap(find.byKey(const Key('deleted-restore')));
    await _settle(tester);
    expect(find.text('2 restored'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNothing);

    final rows = (await tester.runAsync(
      () => db.select(db.transactions).get(),
    ))!;
    final byId = {for (final r in rows) r.id: r};
    // Both sides back, paired with each other.
    expect(byId[ids.out]!.transferPairId, ids.into);
    expect(byId[ids.into]!.transferPairId, ids.out);
    // The copy stays and the deleted one is not put back beside it, so the
    // salary counts once.
    expect(byId.containsKey(ids.copy), isTrue);
    expect(byId.containsKey(ids.salary), isFalse);
  });

  testAppWidgets('screen 4: Delete now with nothing chosen asks, then '
      'removes all of them for good', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = openTestDatabase();
    await tester.runAsync(() async {
      final cash = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Cash',
              type: AccountType.cash,
              openingDate: DateTime.utc(2026, 9),
            ),
          );
      final transactions = DriftTransactionsRepository(db);
      final edits = TransactionEdits(db, transactions, clock: _now);
      for (final name in ['Kibanda', 'Matatu']) {
        await edits.delete(
          await transactions.add(
            TransactionsCompanion.insert(
              accountId: cash,
              occurredAt: DateTime.utc(2026, 11, 18, 5, 15),
              amountMinor: 20000,
              direction: TransactionDirection.outflow,
              source: TransactionSource.manual,
              counterpartyName: Value(name),
            ),
          ),
        );
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(_now),
          activeSpaceProvider.overrideWithValue(Space.personal),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const RecentlyDeletedTransactionsScreen(),
        ),
      ),
    );
    await _settle(tester);
    expect(find.byType(CheckboxListTile), findsNWidgets(2));

    await tester.tap(find.byKey(const Key('deleted-delete-now')));
    await _settle(tester);
    expect(find.text('Delete all of these for good?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await _settle(tester);
    expect(find.byType(CheckboxListTile), findsNothing);
    final left = (await tester.runAsync(
      () => db.select(db.deletedTransactions).get(),
    ))!;
    expect(left, isEmpty);
  });
}
