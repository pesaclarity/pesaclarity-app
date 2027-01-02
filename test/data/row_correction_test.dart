// Phase 1, screen 5 (decision D-11): a row read from a message can be
// corrected to money out, money in or an own move, and its category set.
// The message's amount, date and code stay; the correction is kept apart,
// in the row's edit history, and can be undone. Made-up accounts, names,
// codes and amounts.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/ledger/row_correction.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftTransactionsRepository transactions;
  late TransactionEdits edits;
  late JournalRepository journal;
  late int mpesa;
  late int bank;
  late int cash;
  var receipts = 0;
  final now = DateTime.utc(2026, 12, 20, 9);

  Future<int> account(String name, AccountType type) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          openingDate: eat(2026, 1, 1),
          openingBalanceMinor: Value(kes(20000)),
        ),
      );

  setUp(() async {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
    edits = TransactionEdits(db, transactions, clock: () => now);
    journal = JournalRepository(db, clock: () => now);
    mpesa = await account('M-Pesa', AccountType.mpesa);
    bank = await account('KCB', AccountType.bank);
    cash = await account('Cash', AccountType.cash);
  });
  tearDown(() => db.close());

  Future<int> message(
    int accountId,
    int shillings,
    TransactionDirection direction, {
    String? name = 'JAVA HOUSE',
  }) {
    final receipt = 'TLE${(++receipts).toString().padLeft(7, '0')}';
    return transactions.add(
      TransactionsCompanion.insert(
        accountId: accountId,
        occurredAt: eat(2026, 12, 14, 13, 5),
        amountMinor: kes(shillings),
        direction: direction,
        kind: const Value(TransactionKind.till),
        source: TransactionSource.sms,
        counterpartyName: Value(name),
        receiptNo: Value(receipt),
        messageHash: Value('hash-$receipt'),
        dedupeKey: Value('$receipt|${kes(shillings)}'),
      ),
    );
  }

  Future<TransactionRecord> row(int id) =>
      (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();

  Future<int> held(int accountId) async {
    await journal.sync();
    return (await journal.balances())[(BookAccount.money(accountId), 'KES')] ??
        0;
  }

  test('money out corrected to money in: the message facts stay, the '
      'correction is kept apart and undone', () async {
    final id = await message(mpesa, 1200, TransactionDirection.outflow);
    final food = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Refunds test',
            type: CategoryType.income,
          ),
        );
    final before = await row(id);
    expect(await held(mpesa), kes(18800));

    expect(
      await edits.correct(id, RowCorrection(RowType.moneyIn, categoryId: food)),
      isTrue,
    );
    final after = await row(id);
    expect(after.direction, TransactionDirection.inflow);
    expect(after.categoryOverrideId, food);
    expect(
      (after.amountMinor, after.occurredAt, after.receiptNo, after.source),
      (before.amountMinor, before.occurredAt, before.receiptNo, before.source),
    );
    expect(await held(mpesa), kes(21200));
    expect(await journal.unbalanced(), isEmpty);
    // As the message said it, kept apart.
    expect((await edits.asRead(id))!.direction, TransactionDirection.outflow);
    final version = (await edits.historyOf(id)).single;
    expect(version.source, 'correction');

    expect(await edits.undoEdit(id), isTrue);
    final back = await row(id);
    expect(back.direction, TransactionDirection.outflow);
    expect(back.categoryOverrideId, isNull);
    expect(await held(mpesa), kes(18800));
  });

  test('corrected to an own move to cash: cash gets its side, it is not '
      'spending; Undo takes the side away', () async {
    final id = await message(mpesa, 3000, TransactionDirection.outflow);
    expect(
      await edits.correct(
        id,
        RowCorrection(RowType.ownMove, otherAccountId: cash),
      ),
      isTrue,
    );
    expect((await row(id)).transferAccountId, cash);
    expect(await held(cash), kes(23000));
    expect(await held(mpesa), kes(17000));
    expect(await journal.unbalanced(), isEmpty);

    await edits.undoEdit(id);
    expect((await row(id)).transferAccountId, isNull);
    expect(await held(cash), kes(20000));
  });

  test('an own move corrected to money out declines its pair; Undo pairs '
      'them again', () async {
    final out = await message(mpesa, 5000, TransactionDirection.outflow);
    final into = await message(
      bank,
      5000,
      TransactionDirection.inflow,
      name: null,
    );
    await transactions.match(out, into);

    await edits.correct(out, const RowCorrection(RowType.moneyOut));
    expect((await row(out)).transferPairId, isNull);
    expect((await row(into)).transferPairId, isNull);

    await edits.undoEdit(out);
    expect((await row(out)).transferPairId, into);
    expect((await row(into)).transferPairId, out);
  });

  test(
    'an own move with no other account is refused; nothing changes',
    () async {
      final id = await message(mpesa, 700, TransactionDirection.outflow);
      expect(
        await edits.correct(id, const RowCorrection(RowType.ownMove)),
        isFalse,
      );
      expect(
        await edits.correct(
          id,
          RowCorrection(RowType.ownMove, otherAccountId: mpesa),
        ),
        isFalse,
      );
      expect(await edits.historyOf(id), isEmpty);
    },
  );

  group('Not a transaction (D-11, S6)', () {
    Future<List<(String, int, String?, int?)>> observations() async => [
      for (final o in await (db.select(
        db.balanceObservations,
      )..orderBy([(o) => OrderingTerm(expression: o.id)])).get())
        (o.kind, o.balanceMinor, o.messageHash, o.transactionId),
    ];

    test('its money leaves, its balance is kept as evidence, and a rescan '
        'does not read it again', () async {
      final before = await held(mpesa);
      final id = await message(mpesa, 1200, TransactionDirection.outflow);
      await (db.update(db.transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(balanceAfterMinor: Value(kes(18800))),
      );
      expect(await held(mpesa), before - kes(1200));
      final hash = (await row(id)).messageHash!;
      expect(await observations(), [('message', kes(18800), null, id)]);

      final deleted = await edits.notATransaction(id);
      expect(deleted, isNotNull);
      expect(
        await (db.select(db.transactions)..where((t) => t.id.equals(id))).get(),
        isEmpty,
      );
      // Its money impact is removed.
      expect(await held(mpesa), before);
      // The balance its message printed stays, with no transaction.
      expect(await observations(), [('enquiry', kes(18800), hash, null)]);
      // Waiting in Recently deleted, why and from where; its tombstone
      // stops a rescan reading it again.
      final kept = await db.select(db.deletedTransactions).getSingle();
      expect((kept.transactionId, kept.source), (id, 'not_a_transaction'));
      expect(kept.snapshot, contains(notTransactionReason));
      expect((await db.select(db.tombstones).getSingle()).messageHash, hash);
      await transactions.addNew([
        TransactionsCompanion.insert(
          accountId: mpesa,
          occurredAt: eat(2026, 12, 14, 13, 5),
          amountMinor: kes(1200),
          direction: TransactionDirection.outflow,
          source: TransactionSource.sms,
          messageHash: Value(hash),
        ),
      ]);
      expect(await db.select(db.transactions).get(), isEmpty);
    });

    test('restored, it counts again and its message holds the balance '
        'again', () async {
      final id = await message(mpesa, 1200, TransactionDirection.outflow);
      await (db.update(db.transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(balanceAfterMinor: Value(kes(18800))),
      );
      final deleted = (await edits.notATransaction(id))!;
      expect(await edits.restore(deleted), isTrue);
      expect((await row(id)).amountMinor, kes(1200));
      expect(await observations(), [('message', kes(18800), null, id)]);
    });

    test('purged after 30 days, the balance stays as evidence', () async {
      final id = await message(mpesa, 1200, TransactionDirection.outflow);
      await (db.update(db.transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(balanceAfterMinor: Value(kes(18800))),
      );
      await edits.notATransaction(id);
      final later = TransactionEdits(
        db,
        transactions,
        clock: () => now.add(const Duration(days: 31)),
      );
      expect(await later.forgetOld(), 1);
      expect(await observations(), [
        (
          'enquiry',
          kes(18800),
          'hash-TLE${receipts.toString().padLeft(7, '0')}',
          null,
        ),
      ]);
    });
  });
}
