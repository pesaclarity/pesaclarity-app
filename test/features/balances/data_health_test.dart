// The balance check's data health, gap choices and month close (mockup
// 03), on the synthetic balances scenario: counted from the gaps, read
// only, and nothing offered that cannot be kept.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';

import '../../helpers/test_app.dart';
import 'balances_harness.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = openTestDatabase());

  testAppWidgets('data health counts the gaps; a month can be closed', (
    tester,
  ) async {
    await tester.runAsync(() => seedScenario(db));
    await pumpBalances(tester, db, AppRoutes.balanceCheck);
    Future<void> reach(Finder f) => tester.scrollUntilVisible(
      f,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await reach(find.byKey(const Key('balance-check-health')));
    expect(
      find.descendant(
        of: find.byKey(const Key('health-twice')),
        matching: find.text('1 found above'),
      ),
      findsOneWidget,
      reason: 'the M-Pesa payment from a message and a statement',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('health-transfers')),
        matching: find.text('None found'),
      ),
      findsOneWidget,
    );
    // Schema 81 replaced "Not available yet" with the real controls.
    expect(find.byKey(const Key('balance-check-not-yet')), findsNothing);
    await reach(find.byKey(const Key('close-month')));
    await tester.ensureVisible(find.byKey(const Key('close-month')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('close-month')));
    await settleFrames(tester);
    final closed = await tester.runAsync(
      () => db.select(db.periodCloses).get(),
    );
    expect(closed, hasLength(1));
    expect(closed!.single.snapshotJson, isNotEmpty);
    expect(find.byKey(const Key('close-month')), findsNothing);
  });

  testAppWidgets('each account shows what waits for a category (02 A)', (
    tester,
  ) async {
    final ids = await tester.runAsync(() => seedScenario(db));
    await pumpBalances(tester, db, AppRoutes.balances);
    final tag = find.byKey(Key('to-sort-${ids!.mpesa}'));
    expect(tag, findsOneWidget);
    expect(
      find.descendant(of: tag, matching: find.textContaining('to sort')),
      findsOneWidget,
    );
    expect(find.byKey(Key('to-sort-${ids.cash}')), findsNothing);
    await tester.tap(find.byKey(Key('balance-account-${ids.mpesa}')));
    await settleFrames(tester);
    expect(find.byKey(const Key('account-to-sort')), findsOneWidget);
  });

  testAppWidgets('a gap kept as still waiting, on its own, with a reason', (
    tester,
  ) async {
    await tester.runAsync(() => seedScenario(db));
    await pumpBalances(tester, db, AppRoutes.balanceCheck);
    final card = find.byWidgetPredicate(
      (w) =>
          w is InkWell &&
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('gap-'),
    );
    await tester.tap(card.first);
    await settleFrames(tester);
    final waiting = find.byKey(const Key('gap-still-waiting'));
    await tester.scrollUntilVisible(
      waiting,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(waiting);
    await settleFrames(tester);
    await tester.enterText(
      find.byKey(const Key('reason-field')),
      'Bank reversal expected',
    );
    await tester.tap(find.byKey(const Key('reason-save')));
    await settleFrames(tester);
    final kept = await tester.runAsync(
      () => db.select(db.reconciliationExceptions).get(),
    );
    expect(kept, hasLength(1));
    expect(kept!.single.status, 'open');
    expect(kept.single.reason, 'Bank reversal expected');
    expect(
      kept.single.gapMinor,
      kept.single.actualMinor - kept.single.expectedMinor,
    );
    expect(find.byKey(const Key('gap-kept')), findsOneWidget);
  });

  testAppWidgets('the loan check saves one adjustment with a reason (03 C)', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await seedScenario(db);
      await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              lender: 'Sample student loan',
              type: DebtType.bankLoan,
              startingBalanceMinor: 19890000,
            ),
          );
    });
    await pumpBalances(tester, db, AppRoutes.balanceCheck);
    final tile = find.textContaining('Sample student loan');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
    await settleFrames(tester);
    await tester.tap(tile);
    await settleFrames(tester);
    await tester.enterText(find.byKey(const Key('lender-balance')), '212400');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await settleFrames(tester);
    expect(find.byKey(const Key('loan-gap')), findsOneWidget);
    final save = find.byKey(const Key('loan-save'));
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('loan-reason')), 'Interest');
    await settleFrames(tester);
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await settleFrames(tester);
    final rows = await tester.runAsync(
      () => db.select(db.debtInterestAdjustments).get(),
    );
    expect(rows!.single.amountMinor, 1350000);
    expect(rows.single.reason, 'Interest');
  });

  testAppWidgets('journal entries that keep the v82 guard out are named', (
    tester,
  ) async {
    await tester.runAsync(() => seedScenario(db));
    // Read from journalGuardConflicts (covered with real rows in
    // journal_guard_migration_test); a repost reverses such pairs, so the
    // ids are given here as an upgrade that could not make the guard
    // leaves them.
    await pumpBalances(
      tester,
      db,
      AppRoutes.balanceCheck,
      overrides: [
        journalGuardConflictsProvider.overrideWith((ref) async => [9001, 9002]),
      ],
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('health-twice')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('health-twice')),
        matching: find.textContaining('Journal entries 9001, 9002'),
      ),
      findsOneWidget,
    );
  });
}
