// Audit B11: an automatic repair never removes a stored transaction
// silently. The B11 test is the audit repro, unchanged. Synthetic data.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/balances_repair.dart';
import 'package:pesaclarity/src/data/repositories/correction_trail.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  test('B11 repairs that remove stored transactions keep a trail', () async {
    final db = openTestDatabase();
    final acct = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026, 11),
          ),
        );
    for (var i = 0; i < 2; i++) {
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: acct,
              occurredAt: DateTime.utc(2026, 11, 10, 6),
              amountMinor: kes(700),
              direction: TransactionDirection.outflow,
              source: TransactionSource.sms,
              receiptNo: const Value('TST0000001'),
              messageHash: const Value('hash-1'),
            ),
          );
    }
    final removed = await removeMessageCopies(db);
    expect(removed, 1);
    final kept = await db.select(db.deletedTransactions).get();
    expect(
      kept,
      isNotEmpty,
      reason:
          'a stored transaction was hard-deleted by an automatic repair '
          'with no record of what was removed or why',
    );
  });

  test(
    'the trail names the row kept and the repair; it can come back',
    () async {
      final db = openTestDatabase();
      final acct = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'M-Pesa',
              type: AccountType.mpesa,
              openingDate: DateTime.utc(2026, 11),
            ),
          );
      final ids = [
        for (var i = 0; i < 2; i++)
          await db
              .into(db.transactions)
              .insert(
                TransactionsCompanion.insert(
                  accountId: acct,
                  occurredAt: DateTime.utc(2026, 11, 10, 6),
                  amountMinor: kes(700),
                  direction: TransactionDirection.outflow,
                  source: TransactionSource.sms,
                  receiptNo: const Value('TST0000001'),
                  messageHash: const Value('hash-1'),
                ),
              ),
      ];
      expect(await removeMessageCopies(db), 1);
      final left = await db.select(db.transactions).get();
      expect([for (final t in left) t.id], [ids.first], reason: 'oldest stays');

      final trail = await trailOf(db, ids.last);
      expect(trail, hasLength(1));
      expect(trail.single.action, TrailAction.repairRemoved);
      expect(trail.single.keptId, ids.first);
      expect(trail.single.repairVersion, balancesRepairVersion);
      expect(trail.single.reason, RepairWhy.sameMessage);
      expect(trail.single.snapshot, contains('"amountMinor":${kes(700)}'));

      final deleted = await db.select(db.deletedTransactions).get();
      expect(deleted.single.snapshot, contains(RepairWhy.sameMessage));

      // Put back from Recently deleted; the trail keeps the removal.
      final edits = TransactionEdits(db, DriftTransactionsRepository(db));
      expect(await edits.restoreDeleted(ids.last), isTrue);
      expect(await db.select(db.transactions).get(), hasLength(2));
      expect(await trailOf(db, ids.last), hasLength(1));
    },
  );
}
