// Every one-tap fix on the balance check shows Undo, and Undo puts the
// books back as they were: what a fix removed comes back through Recently
// deleted, what it added goes there. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pesaclarity/src/data/database/app_database.dart' hide Tag;
import 'package:pesaclarity/src/data/repositories/correction_trail.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/routing/app_routes.dart';

import '../../domain/fixtures.dart';
import '../../helpers/test_app.dart';
import 'balances_harness.dart';
import 'gap_resolution_test.dart' show openGap, seedGap;

/// M-Pesa said 3,000 at 13:07 on 8 November; 150 came in at 17:22 and it
/// then said 1,150, so 2,000 out is not explained. KCB, which prints no
/// balance, shows that 2,000 going out at 15:00: recorded on the wrong
/// account. Returns (M-Pesa, KCB).
Future<(int, int)> seedWrongAccount(AppDatabase db) async {
  Future<int> account(String name, AccountType type) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          openingDate: eat(2026, 11, 1, 0),
        ),
      );
  final mpesa = await account('M-Pesa', AccountType.mpesa);
  final kcb = await account('KCB', AccountType.bank);
  var n = 0;
  TransactionsCompanion tx(
    int accountId,
    DateTime at,
    int amount, {
    bool into = false,
    int? balance,
  }) => TransactionsCompanion.insert(
    accountId: accountId,
    occurredAt: at,
    amountMinor: amount,
    direction: into
        ? TransactionDirection.inflow
        : TransactionDirection.outflow,
    kind: Value(into ? TransactionKind.received : TransactionKind.till),
    counterpartyName: const Value('EXAMPLE'),
    source: TransactionSource.sms,
    dedupeKey: Value('undo-${n++}'),
    receiptNo: Value('TST00005$n'),
    balanceAfterMinor: Value(balance),
  );
  await DriftTransactionsRepository(db).addNew([
    tx(mpesa, eat(2026, 11, 8, 13, 7), kes(60), balance: kes(3000)),
    tx(kcb, eat(2026, 11, 8, 15), kes(2000)),
    tx(
      mpesa,
      eat(2026, 11, 8, 17, 22),
      kes(150),
      into: true,
      balance: kes(1150),
    ),
  ]);
  return (mpesa, kcb);
}

/// M-Pesa paid 1,000 with Fuliza drawing all of it (fee 10); 2,000 came
/// in with no balance printed; after 100 out, M-Pesa said 1,300 where the
/// records give 1,900: 600 may have gone to repay the 1,010 owed.
Future<int> seedFuliza(AppDatabase db) async {
  final mpesa = await db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: 'M-Pesa',
          type: AccountType.mpesa,
          openingDate: eat(2026, 11, 1, 0),
          institutionId: const Value('mpesa'),
        ),
      );
  var n = 0;
  TransactionsCompanion tx(
    DateTime at,
    int amount, {
    bool into = false,
    TransactionKind kind = TransactionKind.till,
    int fee = 0,
    int? balance,
    int? owed,
  }) => TransactionsCompanion.insert(
    accountId: mpesa,
    occurredAt: at,
    amountMinor: amount,
    direction: into
        ? TransactionDirection.inflow
        : TransactionDirection.outflow,
    kind: Value(kind),
    feeMinor: Value(fee),
    counterpartyName: const Value('EXAMPLE'),
    source: TransactionSource.sms,
    dedupeKey: Value('undo-fuliza-${n++}'),
    receiptNo: Value('TST00006$n'),
    balanceAfterMinor: Value(balance),
    owedAfterMinor: Value(owed),
  );
  await DriftTransactionsRepository(db).addNew([
    tx(
      eat(2026, 11, 10, 9, 5).subtract(const Duration(seconds: 20)),
      kes(1000),
      into: true,
      kind: TransactionKind.fulizaDraw,
      fee: kes(10),
      owed: kes(1010),
    ),
    tx(eat(2026, 11, 10, 9, 5), kes(1000), balance: 0),
    tx(
      eat(2026, 11, 11, 9),
      kes(2000),
      into: true,
      kind: TransactionKind.received,
    ),
    tx(eat(2026, 11, 12, 9), kes(100), balance: kes(1300)),
  ]);
  return mpesa;
}

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());

  Future<T> read<T>(WidgetTester tester, Future<T> Function() query) async =>
      (await tester.runAsync(query)) as T;

  Future<List<TransactionRecord>> rows(WidgetTester tester) => read(
    tester,
    () => (db.select(
      db.transactions,
    )..orderBy([(t) => OrderingTerm.asc(t.id)])).get(),
  );

  Future<Set<(int, int)>> tags(WidgetTester tester) => read(
    tester,
    () async => {
      for (final t in await db.select(db.transactionTags).get())
        (t.transactionId, t.tagId),
    },
  );

  // Changed for Phase 1, S4 (D-10): a deletion put back stays as history
  // with its restored time, so what Recently deleted still keeps is the
  // rows not put back (it was every row).
  Future<List<DeletedTransactionRow>> deleted(WidgetTester tester) => read(
    tester,
    () => (db.select(
      db.deletedTransactions,
    )..where((d) => d.restoredAt.isNull())).get(),
  );

  Future<int> gaps(WidgetTester tester, ProviderContainer c, int id) async =>
      (await read(
        tester,
        () => c.read(balancesOverviewProvider.future),
      )).byId(id)!.check.gaps.length;

  Future<void> undo(WidgetTester tester) async {
    expect(find.text('Fixed.'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(find.text('Undone.'), findsOneWidget);
  }

  /// The statement copy in [seedScenario], proven by its code, tagged.
  Future<(int, int, int)> taggedCopy(WidgetTester tester) => read(
    tester,
    () async {
      await seedScenario(db);
      await proveStatementCopy(db);
      final all = await db.select(db.transactions).get();
      final copy = all.singleWhere(
        (r) => r.source == TransactionSource.statement,
      );
      final kept = all.singleWhere(
        (r) => r.amountMinor == kes(1200) && r.source == TransactionSource.sms,
      );
      final tag = await db
          .into(db.tags)
          .insert(TagsCompanion.insert(name: 'groceries'));
      await db
          .into(db.transactionTags)
          .insert(
            TransactionTagsCompanion.insert(transactionId: copy.id, tagId: tag),
          );
      return (copy.id, kept.id, tag);
    },
  );

  Future<void> copyIsBack(
    WidgetTester tester, {
    required List<TransactionRecord> before,
    required int copy,
    required int kept,
    required int tag,
  }) async {
    expect(await rows(tester), before);
    expect(await tags(tester), {(copy, tag)});
    expect(await deleted(tester), isEmpty);
    final trail = await read(tester, () => trailOf(db, copy));
    expect(
      [for (final t in trail) t.action],
      [TrailAction.copyRemoved, TrailAction.restored],
    );
    expect(trail.last.keptId, kept);
  }

  testAppWidgets('Fix all: Undo puts the copy back with its tag', (
    tester,
  ) async {
    final (copy, kept, tag) = await taggedCopy(tester);
    final before = await rows(tester);
    await pumpBalances(tester, db, AppRoutes.balanceCheck);
    final fixAll = find.byKey(const Key('balance-check-fix-all'));
    await tester.ensureVisible(fixAll);
    await settle(tester);
    await tester.tap(fixAll);
    await settle(tester);
    expect((await rows(tester)).map((r) => r.id), isNot(contains(copy)));
    expect(await tags(tester), {(kept, tag)});
    expect(await deleted(tester), hasLength(1));

    await undo(tester);
    await copyIsBack(tester, before: before, copy: copy, kept: kept, tag: tag);
  });

  testAppWidgets('Remove the copy: Undo puts the copy back with its tag', (
    tester,
  ) async {
    final (copy, kept, tag) = await taggedCopy(tester);
    final before = await rows(tester);
    await pumpBalances(tester, db, AppRoutes.balanceCheck);
    await openGap(tester);
    // The sheet's, over the card's.
    final remove = find.text('Remove the copy').last;
    await tester.ensureVisible(remove);
    await settle(tester);
    await tester.tap(remove);
    await settle(tester);
    expect((await rows(tester)).map((r) => r.id), isNot(contains(copy)));
    expect(await deleted(tester), hasLength(1));

    await undo(tester);
    await copyIsBack(tester, before: before, copy: copy, kept: kept, tag: tag);
  });

  testAppWidgets('Move it here: Undo moves it back to its account', (
    tester,
  ) async {
    final (mpesa, kcb) = await read(tester, () => seedWrongAccount(db));
    final before = await rows(tester);
    final moved = before.singleWhere((r) => r.accountId == kcb);
    final c = await pumpBalances(tester, db, AppRoutes.balanceCheck);
    await openGap(tester);
    expect(
      find.descendant(
        of: find.byKey(const Key('gap-lead-action')),
        matching: find.text('Move it here'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('gap-lead-action')));
    await settle(tester);
    final after = (await rows(tester)).singleWhere((r) => r.id == moved.id);
    expect(after.accountId, mpesa);
    expect(after.kind, moved.kind);
    expect(await gaps(tester, c, mpesa), 0);

    await undo(tester);
    expect(await rows(tester), before);
    expect(await gaps(tester, c, mpesa), 1);
    expect(await deleted(tester), isEmpty);
  });

  testAppWidgets('It went to Fuliza: Undo takes the repayment back to '
      'Recently deleted', (tester) async {
    await read(tester, () => seedFuliza(db));
    final before = await rows(tester);
    await pumpBalances(tester, db, AppRoutes.balanceCheck);
    await openGap(tester);
    final fuliza = find.text('It went to Fuliza');
    await tester.ensureVisible(fuliza);
    await settle(tester);
    await tester.tap(fuliza);
    await settle(tester);
    final added = (await rows(tester))
        .singleWhere((r) => r.source == TransactionSource.manual);
    expect(added.kind, TransactionKind.fulizaRepayment);
    expect(added.amountMinor, kes(600));

    await undo(tester);
    expect(await rows(tester), before);
    expect((await deleted(tester)).single.transactionId, added.id);
  });

  testAppWidgets("It's just a correction: Undo takes it back, kept in the "
      'trail', (tester) async {
    await read(tester, () => seedGap(db, unread: false));
    final before = await rows(tester);
    await pumpBalances(tester, db, AppRoutes.balanceCheck);
    await openGap(tester);
    await tester.ensureVisible(find.byKey(const Key('gap-correction')));
    await tester.tap(find.byKey(const Key('gap-correction')));
    await settle(tester);
    final correction = (await rows(tester))
        .singleWhere((r) => r.kind == TransactionKind.correction);

    await undo(tester);
    expect(await rows(tester), before);
    expect((await deleted(tester)).single.transactionId, correction.id);
    final trail = await read(tester, () => trailOf(db, correction.id));
    expect(
      [for (final t in trail) t.action],
      [TrailAction.gapCorrection, TrailAction.undone],
    );
  });
}
