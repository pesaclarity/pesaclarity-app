// Phase 1, S4 (decisions D-10, D-12): delete keeps what went with a
// transaction and who deleted it; restore puts it back and says what did
// not come back; after 30 days only a tombstone of hashes, account and day
// is kept, and it still stops the message being read back in.
// Made-up accounts, names, codes and amounts.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/message_reads_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/tombstones.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:ujumbe/ujumbe.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftTransactionsRepository transactions;
  late DateTime now;
  late TransactionEdits edits;
  late int cash;
  late int food;

  setUp(() async {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
    now = DateTime.utc(2026, 12, 2, 9);
    edits = TransactionEdits(db, transactions, clock: () => now);
    cash = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Cash',
            type: AccountType.cash,
            openingDate: eat(2026, 1, 1),
          ),
        );
    food = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion.insert(
            name: 'Food test',
            type: CategoryType.expense,
          ),
        );
  });
  tearDown(() => db.close());

  Future<int> byHand(int shillings, {int? categoryId}) => transactions.add(
    TransactionsCompanion.insert(
      accountId: cash,
      occurredAt: eat(2026, 11, 19, 8),
      amountMinor: kes(shillings),
      direction: TransactionDirection.outflow,
      source: TransactionSource.manual,
      counterpartyName: const Value('Mama Mboga'),
      categoryOverrideId: Value(categoryId),
    ),
  );

  test('delete keeps who, where, the split and the bill; restore puts them '
      'back and keeps the deletion as history', () async {
    final id = await byHand(3000, categoryId: food);
    await db
        .into(db.transactionParts)
        .insert(
          TransactionPartsCompanion.insert(
            transactionId: id,
            position: 0,
            amountMinor: kes(1000),
            categoryId: Value(food),
          ),
        );
    final water = await db
        .into(db.recurring)
        .insert(
          RecurringCompanion.insert(
            name: 'Water',
            categoryId: Value(food),
            amountMinor: kes(1000),
            frequency: RecurrenceFrequency.monthly,
            startDate: DateTime.utc(2026, 1, 5),
          ),
        );
    await db
        .into(db.billAllocations)
        .insert(
          BillAllocationsCompanion.insert(
            transactionId: id,
            recurringId: Value(water),
            dueOn: Value(CalendarDate(2026, 11, 5).startInstant),
            amountMinor: kes(1000),
            currency: 'KES',
            createdAt: now,
          ),
        );

    final deleted = await edits.delete(id);
    expect(deleted!.parts, hasLength(1));
    expect(deleted.billAllocations, hasLength(1));
    expect(await db.select(db.transactionParts).get(), isEmpty);
    expect(await db.select(db.billAllocations).get(), isEmpty);
    final kept = (await db.select(db.deletedTransactions).get()).single;
    expect(
      (kept.deletedBy, kept.source, kept.restoredAt),
      ('person', 'transaction', null),
    );
    expect(await edits.watchDeleted().first, hasLength(1));

    final outcome = await edits.restoreDeletedWithConflicts(id);
    expect(outcome.restored, isTrue);
    expect(outcome.conflicts, isEmpty);
    expect(
      (await db.select(db.transactionParts).get()).single.amountMinor,
      kes(1000),
    );
    expect(
      (await db.select(db.billAllocations).get()).single.recurringId,
      water,
    );
    final history = (await db.select(db.deletedTransactions).get()).single;
    expect(history.restoredAt!.toUtc(), now);
    expect(await edits.watchDeleted().first, isEmpty);
    expect(await edits.restoreDeleted(id), isFalse, reason: 'back already');
  });

  test(
    'restore says what did not come back: a category and a tag gone',
    () async {
      final id = await byHand(500, categoryId: food);
      final tag = await db
          .into(db.tags)
          .insert(TagsCompanion.insert(name: 'Trip'));
      await db
          .into(db.transactionTags)
          .insert(
            TransactionTagsCompanion.insert(transactionId: id, tagId: tag),
          );
      await edits.delete(id);
      await (db.delete(db.tags)..where((t) => t.id.equals(tag))).go();
      await (db.delete(db.categories)..where((c) => c.id.equals(food))).go();

      final outcome = await edits.restoreDeletedWithConflicts(id);
      expect(outcome.restored, isTrue);
      expect(outcome.conflicts, {
        RestoreConflict.categoryGone,
        RestoreConflict.tagGone,
      });
      final row = (await db.select(db.transactions).get()).single;
      expect(row.categoryOverrideId, isNull);
    },
  );

  test('with its account gone it stays in Recently deleted', () async {
    final id = await byHand(500);
    await edits.delete(id);
    await (db.delete(db.accounts)..where((a) => a.id.equals(cash))).go();
    final outcome = await edits.restoreDeletedWithConflicts(id);
    expect(outcome.restored, isFalse);
    expect(outcome.conflicts, {RestoreConflict.accountGone});
    expect(
      (await db.select(db.deletedTransactions).get()).single.restoredAt,
      isNull,
    );
  });

  test('restore all puts back each one', () async {
    final a = await byHand(100);
    final b = await byHand(200);
    await edits.delete(a);
    await edits.delete(b);
    final outcomes = await edits.restoreAll([a, b]);
    expect(outcomes.values.every((o) => o.restored), isTrue);
    expect(await db.select(db.transactions).get(), hasLength(2));
  });

  test('D-12: after 30 days only hashes, account and day are kept, and the '
      'message still never comes back', () async {
    final ingestor = SmsIngestor(
      accounts: DriftAccountsRepository(db),
      transactions: transactions,
      reviewInbox: DriftReviewInboxRepository(db),
      reads: MessageReadsRepository(db),
      parse: (packs, messages) async => parseAll(packs, messages),
    );
    final mpesa = institutionCatalogue.singleWhere((i) => i.id == 'mpesa');
    final message = SmsMessage(
      sender: 'MPESA',
      body:
          'TST0000777 Confirmed. Ksh1,000.00 paid to EXAMPLE SHOP. on '
          '3/11/26 at 10:00 AM.New M-PESA balance is Ksh9,000.00. '
          'Transaction cost, Ksh0.00. Amount you can transact within the '
          'day is 499,000.00.',
      receivedAt: DateTime.utc(2026, 11, 3, 7, 0, 5),
    );
    await ingestor.ingest([message], [mpesa]);
    final row = (await db.select(db.transactions).get()).single;
    await edits.delete(row.id);
    await db
        .into(db.transactionVersions)
        .insert(
          TransactionVersionsCompanion.insert(
            transactionId: row.id,
            before: '{}',
            changedBy: 'person',
            source: 'transaction',
            changedAt: now,
          ),
        );

    now = now.add(const Duration(days: 29));
    expect(await edits.forgetOld(), 0);
    now = now.add(const Duration(days: 2));
    expect(await edits.forgetOld(), 1);

    expect(await db.select(db.deletedTransactions).get(), isEmpty);
    expect(await db.select(db.transactionVersions).get(), isEmpty);
    final t = (await db.select(db.tombstones).get()).single;
    expect(t.messageHash, row.messageHash);
    expect(t.accountId, row.accountId);
    expect(t.amountMinor, isNull);
    expect(t.direction, isNull);
    expect(t.kind, isNull);
    expect(t.receiptNo, hashedCode('TST0000777'));
    expect(
      t.occurredAt.toUtc(),
      CalendarDate.local(row.occurredAt).startInstant.toUtc(),
    );
    expect(t.purgedAt!.toUtc(), now);

    await ingestor.ingest([message], [mpesa]);
    await ingestor.ingest([message], [mpesa], again: true);
    expect(await db.select(db.transactions).get(), isEmpty);
  });
}
