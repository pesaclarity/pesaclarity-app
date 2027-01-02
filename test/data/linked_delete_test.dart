// Phase 1, batch E (screen 3; decisions D-10, D-13): the required
// scenarios for deleting and editing. Made-up accounts, names and amounts.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/transaction_edits.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/ledger/delete_impact.dart';
import 'package:pesaclarity/src/domain/ledger/transaction_changes.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftTransactionsRepository transactions;
  late TransactionEdits edits;
  late JournalRepository journal;
  final now = DateTime.utc(2026, 12, 2, 9);

  Future<int> account(String name, AccountType type, int shillings) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: type,
          openingDate: eat(2026, 1, 1),
          openingBalanceMinor: Value(kes(shillings)),
        ),
      );

  setUp(() {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
    edits = TransactionEdits(db, transactions, clock: () => now);
    journal = JournalRepository(db, clock: () => now);
  });
  tearDown(() => db.close());

  Future<int> held(int accountId) async {
    await journal.sync();
    return (await journal.balances())[(BookAccount.money(accountId), 'KES')] ??
        0;
  }

  Future<int> byHand(
    int accountId,
    int shillings, {
    TransactionDirection direction = TransactionDirection.outflow,
    int? debtId,
  }) => transactions.add(
    TransactionsCompanion.insert(
      accountId: accountId,
      occurredAt: eat(2026, 11, 19, 8),
      amountMinor: kes(shillings),
      direction: direction,
      source: TransactionSource.manual,
      counterpartyName: const Value('Mama Mboga'),
      debtId: Value(debtId),
    ),
  );

  test('KES 10,000, record 2,000 by hand, delete it: 10,000', () async {
    final cash = await account('Cash', AccountType.cash, 10000);
    final id = await byHand(cash, 2000);
    expect(await held(cash), kes(8000));
    final impact = (await edits.impactOf(id))!;
    expect(impact.linked, isFalse, reason: 'a plain one-line confirm');
    await edits.delete(id);
    expect(await held(cash), kes(10000));
    expect(await journal.unbalanced(), isEmpty);
  });

  test('edit that 2,000 to 3,000: 7,000', () async {
    final cash = await account('Cash', AccountType.cash, 10000);
    final id = await byHand(cash, 2000);
    final row = await (db.select(
      db.transactions,
    )..where((t) => t.id.equals(id))).getSingle();
    await edits.edit(
      id,
      TransactionChanges(
        accountId: row.accountId,
        occurredAt: row.occurredAt,
        amountMinor: kes(3000),
        currency: row.currency,
        direction: row.direction,
        counterpartyName: row.counterpartyName,
      ),
    );
    expect(await held(cash), kes(7000));
    expect(await journal.unbalanced(), isEmpty);
  });

  test('delete a linked transfer: both accounts corrected; Undo brings both '
      'back, paired', () async {
    final mpesa = await account('M-Pesa', AccountType.mpesa, 20000);
    final bank = await account('KCB', AccountType.bank, 0);
    final out = await byHand(mpesa, 5000);
    final into = await byHand(
      bank,
      5000,
      direction: TransactionDirection.inflow,
    );
    await transactions.match(out, into);
    expect((await held(mpesa), await held(bank)), (kes(15000), kes(5000)));

    final impact = (await edits.impactOf(out))!;
    expect(impact.linked, isTrue);
    expect(impact.otherSide!.accountName, 'KCB');
    expect(impact.otherSide!.amountMinor, kes(5000));
    expect(impact.otherSide!.outflow, isFalse);

    final deleted = (await edits.delete(out, otherSide: true))!;
    expect((await held(mpesa), await held(bank)), (kes(20000), 0));
    expect(await edits.watchDeleted().first, hasLength(2));

    final back = await edits.restoreWithConflicts(deleted);
    expect(back.restored, isTrue);
    expect(back.conflicts, isEmpty);
    final rows = {
      for (final r in await db.select(db.transactions).get())
        r.id: r.transferPairId,
    };
    expect(rows, {out: into, into: out});
    expect((await held(mpesa), await held(bank)), (kes(15000), kes(5000)));
    expect(await edits.watchDeleted().first, isEmpty);
  });

  test('delete a loan repayment: what is owed goes back up, and the sheet '
      'says by how much first', () async {
    final mpesa = await account('M-Pesa', AccountType.mpesa, 20000);
    final car = await db
        .into(db.debts)
        .insert(
          DebtsCompanion.insert(
            lender: 'Car loan',
            type: DebtType.bankLoan,
            startingBalanceMinor: kes(50000),
          ),
        );
    final repaid = await byHand(mpesa, 4000, debtId: car);
    Future<int> owed() async =>
        (await DriftDebtsRepository(db).debts(today: CalendarDate(2026, 12, 2)))
            .single
            .balanceMinor;
    expect(await owed(), kes(46000));

    final impact = (await edits.impactOf(repaid))!;
    expect(impact.owed!.lender, 'Car loan');
    expect(impact.owed!.beforeMinor, kes(46000));
    expect(impact.owed!.afterMinor, kes(50000));
    // Reading the impact changed nothing.
    expect(await owed(), kes(46000));
    expect(await db.select(db.deletedTransactions).get(), isEmpty);

    await edits.delete(repaid);
    expect(await owed(), kes(50000));
    expect(await held(mpesa), kes(20000));
  });

  test('D-13: one an invoice payment holds is refused, saying which record; '
      'nothing changes', () async {
    final bank = await account('KCB', AccountType.bank, 0);
    final id = await byHand(bank, 9000, direction: TransactionDirection.inflow);
    final client = await db
        .into(db.clients)
        .insert(ClientsCompanion.insert(name: 'Acme Sample', createdAt: now));
    final invoice = await db
        .into(db.invoices)
        .insert(
          InvoicesCompanion.insert(
            number: 'INV-014',
            client: 'Acme Sample',
            issuedOn: now,
            billBy: 'hours',
            hoursDetail: 'day',
            withholding: 'none',
            feesMinor: kes(9000),
            feesShownMinor: kes(9000),
            createdAt: now,
            clientId: Value(client),
          ),
        );
    await db
        .into(db.invoicePayments)
        .insert(
          InvoicePaymentsCompanion.insert(
            invoiceId: invoice,
            transactionId: Value(id),
            paidOn: now,
            appliedMinor: kes(9000),
            invoicedMinor: kes(9000),
            arrivedMinor: kes(9000),
            receivedMinor: kes(9000),
            receivedCurrency: 'KES',
            bankRateMicros: 1000000,
            referenceRateMicros: 1000000,
            createdAt: now,
          ),
        );

    final impact = (await edits.impactOf(id))!;
    expect(impact.refused, isTrue);
    expect(impact.hold!.by, HeldBy.invoicePayment);
    expect(impact.hold!.label, 'INV-014');
    expect(impact.hold!.party, 'Acme Sample');
    expect(impact.hold!.recordId, invoice);

    await expectLater(edits.delete(id), throwsA(isA<DeleteRefused>()));
    expect(await db.select(db.transactions).get(), hasLength(1));
    expect(await db.select(db.deletedTransactions).get(), isEmpty);
    expect(await db.select(db.tombstones).get(), isEmpty);
  });

  test('D-16: the payment a reimbursable expense is linked to is refused, '
      'naming the expense; once unlinked it deletes and the expense '
      'stays', () async {
    final bank = await account('KCB', AccountType.bank, 20000);
    final id = await byHand(bank, 4500);
    final client = await db
        .into(db.clients)
        .insert(ClientsCompanion.insert(name: 'Acme Sample', createdAt: now));
    final expense = await db
        .into(db.reimbursableExpenses)
        .insert(
          ReimbursableExpensesCompanion.insert(
            clientId: Value(client),
            supplier: 'Sample Hotel',
            spentOn: 20261214,
            amountMinor: kes(4500),
            currency: 'KES',
            createdAt: now,
            transactionId: Value(id),
          ),
        );

    final impact = (await edits.impactOf(id))!;
    expect(impact.refused, isTrue);
    expect(impact.hold!.by, HeldBy.reimbursableExpense);
    expect(
      (impact.hold!.recordId, impact.hold!.label, impact.hold!.party),
      (expense, 'Sample Hotel', 'Acme Sample'),
    );
    await expectLater(edits.delete(id), throwsA(isA<DeleteRefused>()));
    await expectLater(edits.notATransaction(id), throwsA(isA<DeleteRefused>()));
    expect(await db.select(db.transactions).get(), hasLength(1));

    await ConsultingBillingRepository(db).unlinkExpensePayment(expense);
    expect((await edits.impactOf(id))!.refused, isFalse);
    await edits.delete(id);
    expect(await db.select(db.transactions).get(), isEmpty);
    final kept = await db.select(db.reimbursableExpenses).getSingle();
    expect((kept.id, kept.transactionId), (expense, null));
  });
}
