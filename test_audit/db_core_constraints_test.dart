// DB architecture review T1 (core tables): constraints the schema should
// hold for the journal and the money tables, but does not. Each one lets a
// stored row break an invariant that today only Dart code protects.
//
// Each test asserts the CORRECT behaviour; a failure proves a defect.
// Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/domain/books/books.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/test_app.dart';

Future<int> _cash(AppDatabase db) => db
    .into(db.accounts)
    .insert(
      AccountsCompanion.insert(
        name: 'EXAMPLE Cash',
        type: AccountType.cash,
        openingDate: eat(2026, 10, 1),
      ),
    );

Future<int> _entry(AppDatabase db, int sourceId, {int? reverses}) async {
  final id = await db
      .into(db.journalEntries)
      .insert(
        JournalEntriesCompanion.insert(
          occurredAt: eat(2026, 11, 20),
          sourceKind: JournalSource.transaction,
          sourceId: sourceId,
          memo: Value(reverses == null ? 'TST entry' : null),
          reverses: Value(reverses),
          recordedAt: eat(2026, 11, 20),
        ),
      );
  final sign = reverses == null ? 1 : -1;
  await db
      .into(db.postings)
      .insert(
        PostingsCompanion.insert(
          entryId: id,
          account: 'spending',
          amountMinor: sign * kes(250),
          currency: 'KES',
        ),
      );
  await db
      .into(db.postings)
      .insert(
        PostingsCompanion.insert(
          entryId: id,
          account: 'money:1',
          amountMinor: -sign * kes(250),
          currency: 'KES',
        ),
      );
  return id;
}

void main() {
  test('an entry can be reversed only once', () async {
    final db = openTestDatabase();
    await _cash(db);
    final e = await _entry(db, 1);
    await _entry(db, 1, reverses: e);
    await expectLater(
      _entry(db, 1, reverses: e),
      throwsA(anything),
      reason:
          'journal_entries.reverses has a plain index only: a second '
          'reversal cancels the entry twice (−250 left in spending)',
    );
  });

  test('a posting is never edited in place', () async {
    final db = openTestDatabase();
    await _cash(db);
    final e = await _entry(db, 1);
    await expectLater(
      db.customStatement(
        'UPDATE postings SET amount_minor = amount_minor * 2 '
        'WHERE entry_id = ?',
        [e],
      ),
      throwsA(anything),
      reason:
          'decision 0018 says entries are never edited; nothing in the '
          'schema stops it',
    );
  });

  test('a transaction amount is never negative', () async {
    final db = openTestDatabase();
    final cash = await _cash(db);
    await expectLater(
      db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: cash,
              occurredAt: eat(2026, 11, 20),
              amountMinor: -kes(100),
              direction: TransactionDirection.outflow,
              source: TransactionSource.manual,
            ),
          ),
      throwsA(anything),
      reason:
          '"Always positive; direction says which way" is a comment, '
          'not a CHECK: a negative outflow is money in',
    );
  });

  test('a transaction names only a lent loan that exists', () async {
    final db = openTestDatabase();
    final cash = await _cash(db);
    await expectLater(
      db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: cash,
              occurredAt: eat(2026, 11, 20),
              amountMinor: kes(100),
              direction: TransactionDirection.outflow,
              source: TransactionSource.manual,
              lentLoanId: const Value(999),
            ),
          ),
      throwsA(anything),
      reason:
          'transactions.lent_loan_id has no foreign key; a dangling id '
          'keeps the row out of spending as "lending" (ledger_role.dart:142)',
    );
  });

  test('one transaction settles at most one quick record', () async {
    final db = openTestDatabase();
    final cash = await _cash(db);
    final paid = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: cash,
            occurredAt: eat(2026, 11, 20),
            amountMinor: kes(500),
            direction: TransactionDirection.inflow,
            source: TransactionSource.sms,
            receiptNo: const Value('TST5550001'),
          ),
        );
    QuickRecordsCompanion record() => QuickRecordsCompanion.insert(
      kind: QuickRecordKind.gotPaid,
      at: eat(2026, 11, 20),
      amountMinor: kes(500),
      method: SalePaymentMethod.mpesa,
      party: const Value('EXAMPLE Customer'),
      transactionId: Value(paid),
    );
    await db.into(db.quickRecords).insert(record());
    await expectLater(
      db.into(db.quickRecords).insert(record()),
      throwsA(anything),
      reason:
          'quick_records_transaction is a plain index: one KES 500 '
          'message can settle two records',
    );
  });
}
