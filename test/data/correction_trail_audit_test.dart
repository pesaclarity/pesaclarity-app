// Audit B7: a balance correction keeps a trail of what was done to it,
// beyond Recently deleted. The B7 test is the audit repro, unchanged.
// Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/balances_repository.dart';
import 'package:pesaclarity/src/data/repositories/correction_trail.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/features/balances/application/balance_actions.dart';

import '../helpers/test_app.dart';

int kes(int s) => s * 100;

Future<int> account(
  AppDatabase db,
  String name,
  AccountType type, {
  required DateTime opened,
  int opening = 0,
}) => db
    .into(db.accounts)
    .insert(
      AccountsCompanion.insert(
        name: name,
        type: type,
        openingDate: opened,
        openingBalanceMinor: Value(opening),
      ),
    );

Future<int> sms(
  AppDatabase db,
  int accountId,
  DateTime at,
  int amount, {
  int? balance,
  bool inflow = false,
  TransactionKind kind = TransactionKind.till,
  TransactionSource source = TransactionSource.sms,
}) => db
    .into(db.transactions)
    .insert(
      TransactionsCompanion.insert(
        accountId: accountId,
        occurredAt: at,
        amountMinor: amount,
        direction: inflow
            ? TransactionDirection.inflow
            : TransactionDirection.outflow,
        kind: Value(kind),
        source: source,
        balanceAfterMinor: Value(balance),
      ),
    );

void main() {
  group('B7 correction trail', () {
    test('undoing a correction leaves a record of what was removed', () async {
      final db = openTestDatabase();
      final mpesa = await account(
        db,
        'M-Pesa',
        AccountType.mpesa,
        opened: DateTime.utc(2026, 11),
      );
      final balances = DriftBalancesRepository(db);
      final id = await balances.setBalance(
        mpesa,
        statedMinor: kes(4000),
        differenceMinor: kes(4000),
        at: DateTime.utc(2026, 11, 10),
        currency: 'KES',
      );
      await balances.undoCorrection(id);
      final kept = await db.select(db.deletedTransactions).get();
      expect(
        kept,
        isNotEmpty,
        reason: 'the correction was hard-deleted with no trail or reason',
      );
    });
  });

  group('B7 guards', () {
    final added = DateTime.utc(2026, 11, 12, 8);
    test('setting a balance keeps who did what, and when', () async {
      final db = openTestDatabase();
      final mpesa = await account(
        db,
        'M-Pesa',
        AccountType.mpesa,
        opened: DateTime.utc(2026, 11),
      );
      final balances = DriftBalancesRepository(db, clock: () => added);
      final id = await balances.setBalance(
        mpesa,
        statedMinor: kes(4000),
        differenceMinor: kes(4000),
        at: DateTime.utc(2026, 11, 10),
        currency: 'KES',
      );
      final trail = await trailOf(db, id);
      expect(trail, hasLength(1));
      expect(trail.single.action, TrailAction.setBalance);
      expect(trail.single.accountId, mpesa);
      expect(trail.single.at.isAtSameMomentAs(added), isTrue);
      expect(trail.single.reason, isNull, reason: 'none given, none made up');
    });

    test('a gap correction names the gap it answers', () async {
      final db = openTestDatabase();
      final bank = await account(
        db,
        'Sample bank',
        AccountType.bank,
        opened: DateTime.utc(2026, 9),
      );
      final a = DateTime.utc(2026, 9, 5, 9);
      final c = DateTime.utc(2026, 10, 1, 9);
      final first = await sms(db, bank, a, kes(100), balance: kes(9900));
      final last = await sms(db, bank, c, kes(100), balance: kes(14800));
      LedgerEntry entry(int id, DateTime at, int balance) => LedgerEntry(
        id: id,
        accountId: bank,
        occurredAt: at,
        amountMinor: kes(100),
        direction: TransactionDirection.outflow,
        kind: TransactionKind.till,
        balanceAfterMinor: balance,
      );
      final to = entry(last, c, kes(14800));
      await recordGapCorrection(
        DriftBalancesRepository(db, clock: () => added),
        BalanceGap(
          accountId: bank,
          from: entry(first, a, kes(9900)),
          to: to,
          expectedMinor: kes(9800),
          reportedMinor: kes(14800),
          between: [to],
          hints: const [GapHint(GapCause.missed)],
        ),
        'KES',
      );
      final trail = await db.select(db.correctionTrail).get();
      expect(trail, hasLength(1));
      expect(trail.single.action, TrailAction.gapCorrection);
      expect(trail.single.checkpointId, last);
    });

    test('undo keeps the correction for good, and it can come back', () async {
      final db = openTestDatabase();
      final journal = JournalRepository(db);
      final mpesa = await account(
        db,
        'M-Pesa',
        AccountType.mpesa,
        opened: DateTime.utc(2026, 11),
      );
      var now = added;
      final balances = DriftBalancesRepository(db, clock: () => now);
      final id = await balances.setBalance(
        mpesa,
        statedMinor: kes(4000),
        differenceMinor: kes(4000),
        at: DateTime.utc(2026, 11, 10),
        currency: 'KES',
      );
      await journal.rebuild();
      Future<int> held() async {
        await journal.sync();
        return (await journal.balances())[(BookAccount.money(mpesa), 'KES')] ??
            0;
      }

      expect(await held(), kes(4000));

      now = added.add(const Duration(hours: 1));
      await balances.undoCorrection(id);
      expect(await held(), 0, reason: 'undone: the balance goes back');
      final undone = await trailOf(db, id);
      expect(
        [for (final t in undone) t.action],
        [TrailAction.setBalance, TrailAction.undone],
      );
      expect(undone.last.snapshot, contains('"amountMinor":${kes(4000)}'));

      final edits = TransactionEdits(
        db,
        DriftTransactionsRepository(db),
        clock: () => now,
      );
      expect(await edits.restoreDeleted(id), isTrue);
      expect(await held(), kes(4000), reason: 'put back from Recently deleted');
      expect((await trailOf(db, id)).last.action, TrailAction.restored);

      // Undone again, then Recently deleted lets go after 30 days: the
      // trail stays.
      await balances.undoCorrection(id);
      now = now.add(keptDeleted + const Duration(days: 1));
      await TransactionEdits(
        db,
        DriftTransactionsRepository(db),
        clock: () => now,
      ).forgetOld();
      expect(await db.select(db.deletedTransactions).get(), isEmpty);
      expect(
        [for (final t in await trailOf(db, id)) t.action],
        [
          TrailAction.setBalance,
          TrailAction.undone,
          TrailAction.restored,
          TrailAction.undone,
        ],
      );
    });
  });
}
