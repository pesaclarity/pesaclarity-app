// Phase 1, S4 (batch E3): each edit keeps its earlier values, and Undo
// puts them back through the same path an edit takes. Made-up accounts,
// names and amounts.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/ledger/edit_history.dart';
import 'package:pesaclarity/src/domain/ledger/transaction_changes.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftTransactionsRepository transactions;
  late TransactionEdits edits;
  late JournalRepository journal;
  late int cash;
  var now = DateTime.utc(2026, 12, 2, 9);

  setUp(() async {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
    edits = TransactionEdits(db, transactions, clock: () => now);
    journal = JournalRepository(db, clock: () => now);
    cash = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Cash',
            type: AccountType.cash,
            openingDate: eat(2026, 1, 1),
            openingBalanceMinor: Value(kes(10000)),
          ),
        );
  });
  tearDown(() => db.close());

  Future<int> held() async {
    await journal.sync();
    return (await journal.balances())[(BookAccount.money(cash), 'KES')] ?? 0;
  }

  Future<TransactionRecord> row(int id) =>
      (db.select(db.transactions)..where((t) => t.id.equals(id))).getSingle();

  TransactionChanges changes(
    TransactionRecord r, {
    int? amount,
    TransactionDirection? direction,
    TransactionKind? kind,
    bool kindChosen = false,
  }) => TransactionChanges(
    accountId: r.accountId,
    occurredAt: r.occurredAt,
    amountMinor: amount ?? r.amountMinor,
    currency: r.currency,
    direction: direction ?? r.direction,
    counterpartyName: r.counterpartyName,
    categoryId: r.categoryOverrideId,
    kind: kind,
    kindChosen: kindChosen,
  );

  Future<int> byHand(int shillings, {TransactionKind? kind}) =>
      transactions.add(
        TransactionsCompanion.insert(
          accountId: cash,
          occurredAt: eat(2026, 11, 19, 8),
          amountMinor: kes(shillings),
          direction: TransactionDirection.outflow,
          source: TransactionSource.manual,
          counterpartyName: const Value('Mama Mboga'),
          kind: Value(kind),
        ),
      );

  test('an edit keeps its earlier values; Undo puts them back and the '
      'balance follows', () async {
    final id = await byHand(2000);
    await edits.edit(id, changes(await row(id), amount: kes(3000)));
    expect(await held(), kes(7000));
    final history = await edits.historyOf(id);
    expect(history, hasLength(1));
    expect(
      (history.single.changedBy, history.single.source),
      ('person', 'transaction'),
    );

    now = now.add(const Duration(minutes: 1));
    expect(await edits.undoEdit(id), isTrue);
    expect((await row(id)).amountMinor, kes(2000));
    expect(await held(), kes(8000));
    expect(await journal.unbalanced(), isEmpty);
    expect(await edits.historyOf(id), isEmpty);
    // Changed for Phase 2, L-10 (edit history, mockup approved 30 Dec
    // 2026): Undo also keeps what the edit made, as a record of the undo,
    // so the edit kept is found by its source, not as the only version.
    final versions = await db.select(db.transactionVersions).get();
    final kept = versions.singleWhere((v) => v.source == 'transaction');
    expect(kept.undoneAt, isNotNull, reason: 'kept as history, undone');
    final record = versions.singleWhere((v) => v.source != 'transaction');
    expect(record.source, 'undo:${kept.id}');
    expect(record.undoneAt, isNotNull, reason: 'never undone itself');
    expect(await edits.undoEdit(id), isFalse, reason: 'nothing left');
  });

  test('two edits undo one at a time, newest first', () async {
    final id = await byHand(2000);
    await edits.edit(id, changes(await row(id), amount: kes(3000)));
    now = now.add(const Duration(minutes: 1));
    await edits.edit(id, changes(await row(id), amount: kes(4000)));
    await edits.undoEdit(id);
    expect((await row(id)).amountMinor, kes(3000));
    await edits.undoEdit(id);
    expect((await row(id)).amountMinor, kes(2000));
  });

  test('a type can be chosen; turned round without one it is cleared, and '
      'Undo brings it back', () async {
    final id = await byHand(500, kind: TransactionKind.fulizaRepayment);
    await edits.edit(
      id,
      changes(await row(id), kind: TransactionKind.till, kindChosen: true),
    );
    expect((await row(id)).kind, TransactionKind.till);

    await edits.edit(
      id,
      changes(await row(id), direction: TransactionDirection.inflow),
    );
    expect((await row(id)).kind, isNull);
    await edits.undoEdit(id);
    final back = await row(id);
    expect(back.kind, TransactionKind.till);
    expect(back.direction, TransactionDirection.outflow);
  });

  test('delete now and the purge take its edit history with it', () async {
    final id = await byHand(2000);
    await edits.edit(id, changes(await row(id), amount: kes(3000)));
    await edits.delete(id);
    await edits.forget([id]);
    expect(await db.select(db.transactionVersions).get(), isEmpty);
  });

  test('Restore earlier value puts back what an edit changed as a new edit, '
      'kept in the history and undone like any other (L-10)', () async {
    final id = await byHand(2000);
    await edits.edit(id, changes(await row(id), amount: kes(3000)));
    now = now.add(const Duration(minutes: 1));
    final first = (await edits.historyOf(id)).single;

    expect(
      await edits.restoreEarlier(id, first.id, {EditField.amount}),
      isTrue,
    );
    expect((await row(id)).amountMinor, kes(2000));
    expect(await held(), kes(8000));
    final history = await edits.historyOf(id);
    expect([for (final v in history) v.source], ['history', 'transaction']);

    // Restoring adds an edit; nothing is removed, and Undo takes it back.
    expect(await edits.undoEdit(id), isTrue);
    expect((await row(id)).amountMinor, kes(3000));
    final (_, kept) = (await edits.editHistory(id))!;
    expect(kept, hasLength(3));
    final steps = editSteps(kept, editSnapshotOf(await row(id)));
    expect(
      [for (final s in steps) (s.source, s.undone)],
      [('history', true), ('transaction', false)],
    );
    expect(
      (steps.first.before.amountMinor, steps.first.after!.amountMinor),
      (kes(3000), kes(2000)),
      reason: 'what the undone restore made is kept',
    );
  });
}
