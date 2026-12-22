// Audit B10/B11 follow-up (owner decision 2026-12-22): the balance check's
// "Remove the copy" never removes a stored transaction silently. The copy
// goes to Recently deleted, with why, and the correction trail keeps it
// with the row kept. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart' hide Tag;
import 'package:pesaclarity/src/data/repositories/balances_repository.dart';
import 'package:pesaclarity/src/data/repositories/correction_trail.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  test('removing a copy keeps it in Recently deleted and the trail', () async {
    final db = openTestDatabase();
    final at = DateTime.utc(2026, 12, 22, 8);
    final acct = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 11),
          ),
        );
    Future<int> row(TransactionSource source) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: acct,
            occurredAt: DateTime.utc(2026, 11, 11, 6),
            amountMinor: kes(1200),
            direction: TransactionDirection.outflow,
            source: source,
            receiptNo: const Value('TST0000011'),
          ),
        );
    final kept = await row(TransactionSource.sms);
    final copy = await row(TransactionSource.statement);
    final tag = await db
        .into(db.tags)
        .insert(TagsCompanion.insert(name: 'groceries'));
    await db
        .into(db.transactionTags)
        .insert(
          TransactionTagsCompanion.insert(transactionId: copy, tagId: tag),
        );

    await DriftBalancesRepository(
      db,
      clock: () => at,
    ).removeCopy(copy, keptId: kept);

    final left = await db.select(db.transactions).get();
    expect([for (final t in left) t.id], [kept]);
    // The tag moves to the row kept, as before.
    expect(
      (await db.select(db.transactionTags).get()).single.transactionId,
      kept,
    );

    final deleted = await db.select(db.deletedTransactions).get();
    expect(deleted.single.transactionId, copy);
    expect(deleted.single.deletedAt.isAtSameMomentAs(at), isTrue);
    expect(deleted.single.snapshot, contains(removedCopyWhy));

    final trail = await trailOf(db, copy);
    expect(trail.single.action, TrailAction.copyRemoved);
    expect(trail.single.keptId, kept);
    expect(trail.single.reason, removedCopyWhy);
    expect(trail.single.repairVersion, isNull);
    expect(trail.single.snapshot, contains('"amountMinor":${kes(1200)}'));

    // Put back from Recently deleted, with its tag; the trail keeps both.
    final edits = TransactionEdits(db, DriftTransactionsRepository(db));
    expect(await edits.restoreDeleted(copy), isTrue);
    expect(await db.select(db.transactions).get(), hasLength(2));
    final tagged = await (db.select(
      db.transactionTags,
    )..where((t) => t.transactionId.equals(copy))).get();
    expect(tagged, hasLength(1));
    expect(await trailOf(db, copy), hasLength(1));
  });

  test('a copy already gone changes nothing', () async {
    final db = openTestDatabase();
    await DriftBalancesRepository(db).removeCopy(41, keptId: 42);
    expect(await db.select(db.deletedTransactions).get(), isEmpty);
    expect(await db.select(db.correctionTrail).get(), isEmpty);
  });
}
