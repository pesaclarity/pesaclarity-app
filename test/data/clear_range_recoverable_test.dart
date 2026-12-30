// Clearing a date range (owner, 29 Dec 2026): the range's transactions go
// to Recently deleted with their full snapshot, for 30 days, and come back
// as they were; an own move cleared on both sides comes back paired, and
// one with its other side outside the range lets go of it. Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/features/spaces/data/space_queries.dart';

import '../helpers/test_app.dart';

void main() {
  test('a cleared range waits in Recently deleted and comes back', () async {
    final db = openTestDatabase();
    addTearDown(db.close);
    final now = DateTime.utc(2026, 12, 29, 9);
    final transactions = DriftTransactionsRepository(db);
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
    Future<int> add(int a, DateTime at, TransactionDirection d, int amount) =>
        transactions.add(
          TransactionsCompanion.insert(
            accountId: a,
            occurredAt: at,
            amountMinor: amount,
            direction: d,
            source: TransactionSource.manual,
          ),
        );
    final nov = DateTime.utc(2026, 11, 10, 9);
    final oct = DateTime.utc(2026, 10, 30, 9);
    // Both sides in November.
    final out = await add(mpesa, nov, TransactionDirection.outflow, 500000);
    final into = await add(bank, nov, TransactionDirection.inflow, 500000);
    await transactions.match(out, into);
    // One side in October, the other in November.
    final octOut = await add(mpesa, oct, TransactionDirection.outflow, 20000);
    final novIn = await add(bank, nov, TransactionDirection.inflow, 20000);
    await transactions.match(octOut, novIn);
    final spend = await add(mpesa, nov, TransactionDirection.outflow, 1200);

    await clearSpaceRange(
      db,
      DateTime.utc(2026, 11),
      DateTime.utc(2026, 12),
      at: now,
    );

    final left = await db.select(db.transactions).get();
    expect([for (final t in left) t.id], [octOut]);
    expect(left.single.transferPairId, isNull);
    final edits = TransactionEdits(db, transactions, clock: () => now);
    final waiting = await edits.watchDeleted().first;
    expect(
      {for (final k in waiting) k.deleted.row.id},
      {out, into, novIn, spend},
    );
    for (final k in waiting) {
      expect(k.goesAt.isAtSameMomentAs(now.add(keptDeleted)), isTrue);
      expect(k.deleted.reason, clearedReason);
    }

    final back = await edits.restoreAll([out, into, spend, novIn]);
    expect(back.keys.toSet(), {out, into, spend, novIn});
    expect(back.values.every((o) => o.restored), isTrue);
    // Its October side is paired elsewhere no more, so it comes back alone.
    expect(back[novIn]!.conflicts, isEmpty);
    final rows = {
      for (final t in await db.select(db.transactions).get()) t.id: t,
    };
    expect(rows.keys.toSet(), {out, into, octOut, novIn, spend});
    expect(rows[out]!.transferPairId, into);
    expect(rows[into]!.transferPairId, out);
    expect(rows[spend]!.amountMinor, 1200);
    expect(await edits.watchDeleted().first, isEmpty);
  });
}
