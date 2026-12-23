// DB architecture review (personal scope): Debts, LentLoans, LoanPayments
// and DebtInterestAdjustments against the journal. Each test asserts the
// CORRECT behaviour (register and journal hold one liability or
// receivable), so a failure proves the defect. Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/lending_repository.dart';
import 'package:pesaclarity/src/data/repositories/loan_links_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftTransactionsRepository transactions;
  late DriftDebtsRepository debts;
  late DriftLendingRepository lending;
  late DriftLoanLinksRepository links;
  late int account;
  final today = CalendarDate(2026, 12, 1);

  setUp(() async {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
    debts = DriftDebtsRepository(db);
    lending = DriftLendingRepository(db);
    links = DriftLoanLinksRepository(db);
    account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'M-Pesa',
            type: AccountType.mpesa,
            openingDate: DateTime.utc(2026),
          ),
        );
  });

  Future<int> move(
    int day,
    int amount, {
    required bool inflow,
    String party = 'EXAMPLE FRIEND',
  }) => transactions.add(
    TransactionsCompanion.insert(
      accountId: account,
      occurredAt: DateTime.utc(2026, 11, day, 9),
      amountMinor: amount,
      direction: inflow
          ? TransactionDirection.inflow
          : TransactionDirection.outflow,
      kind: Value(inflow ? TransactionKind.received : TransactionKind.sent),
      source: TransactionSource.sms,
      counterpartyName: Value(party),
      receiptNo: Value('TXA${day}00$amount'),
    ),
  );

  Future<int> journal(BookAccount a) async {
    final repo = JournalRepository(db);
    await repo.sync();
    return (await repo.balances())[(a, 'KES')] ?? 0;
  }

  group('LoanPayments: a second, unposted record of repayments', () {
    test('L1 a hand repayment on a borrowed loan moves the journal\'s '
        'Borrowed as it moves the register', () async {
      final inflow = await move(1, 10000000, inflow: true);
      await links.borrow(inflow); // family debt of 100,000, linked
      final debt = (await db.select(db.debts).get()).single.id;
      expect(await journal(BookAccount.borrowed), 10000000);
      await debts.recordPayment(debt, DateTime.utc(2026, 11, 10), 2000000);
      final register = (await debts.debts(today: today)).single.balanceMinor;
      expect(register, 8000000);
      expect(
        await journal(BookAccount.borrowed),
        register,
        reason:
            'register (debts + loan_payments) says 80,000 owed; journal '
            'Borrowed (net worth\'s balance sheet, Books) keeps 100,000: '
            'loan_payments principal never posts, and no money account '
            'paid it',
      );
    });

    test('L2 a hand repayment on money lent moves Owed to you as it moves '
        'the register', () async {
      final out = await move(1, 1000000, inflow: false);
      final loan = await links.lend(
        out,
        person: 'Example Friend',
        amountMinor: 1000000,
        lentOn: CalendarDate(2026, 11, 1),
      );
      expect(await journal(BookAccount.owedToYou), 1000000);
      await lending.recordPayment(loan, DateTime.utc(2026, 11, 5), 400000);
      final register = (await lending.lent()).single.outstandingAt(today);
      expect(register, 600000);
      expect(
        await journal(BookAccount.owedToYou),
        register,
        reason: 'register 6,000 vs journal Owed to you 10,000',
      );
    });
  });

  group('LentLoans: amount stored apart from the transaction that lent it', () {
    test('L3 the loan register and the journal agree on what was lent '
        '(or a mismatched amount is refused)', () async {
      final out = await move(1, 1000000, inflow: false);
      Object? refused;
      try {
        await links.lend(
          out,
          person: 'Example Friend',
          amountMinor: 1200000, // typed 12,000 against a 10,000 payment
          lentOn: CalendarDate(2026, 11, 1),
        );
      } on Object catch (e) {
        refused = e;
      }
      if (refused != null) return;
      final register = (await lending.lent()).single.outstandingAt(today);
      expect(
        await journal(BookAccount.owedToYou),
        register,
        reason:
            'lent_loans.amount_minor 12,000 vs the linked transaction '
            '10,000 posted to Owed to you: two amounts for one loan',
      );
    });

    test('L4 a repayment larger than the loan does not push Owed to you '
        'below zero while the register shows 0', () async {
      final out = await move(1, 1000000, inflow: false);
      await links.lend(
        out,
        person: 'Example Friend',
        amountMinor: 1000000,
        lentOn: CalendarDate(2026, 11, 1),
      );
      final back = await move(20, 1500000, inflow: true);
      expect(await links.paidBack(back), isTrue);
      final register = (await lending.lent()).single.outstandingAt(today);
      expect(register, 0);
      expect(
        await journal(BookAccount.owedToYou),
        register,
        reason:
            'register caps the 15,000 at the 10,000 owed; the journal takes '
            'all 15,000 off Owed to you (an asset of -5,000)',
      );
    });
  });

  group('Journal follows the register tables', () {
    test('L5 a loan interest adjustment reaches the journal without waiting '
        'for an unrelated transaction', () async {
      final keeper = JournalKeeper(db)..start();
      addTearDown(keeper.stop);
      final debt = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              lender: 'Example Bank',
              type: DebtType.bankLoan,
              startingBalanceMinor: 1000000,
            ),
          );
      await move(1, 50000, inflow: false, party: 'EXAMPLE SHOP');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await keeper.idle;
      await db
          .into(db.debtInterestAdjustments)
          .insert(
            DebtInterestAdjustmentsCompanion.insert(
              debtId: debt,
              onDate: DateTime.utc(2026, 11, 15),
              amountMinor: 15000,
              reason: 'Lender statement',
              lenderBalanceMinor: 1015000,
              appBalanceMinor: 1000000,
              createdAt: DateTime.utc(2026, 11, 15),
            ),
          );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await keeper.idle;
      final posted =
          await (db.select(db.journalEntries)..where(
                (e) =>
                    e.sourceKind.equalsValue(JournalSource.interestAdjustment),
              ))
              .get();
      expect(
        posted,
        hasLength(1),
        reason:
            'JournalKeeper follows only transactions, payees, categories, '
            'accounts, declined_transfers and balance_records; '
            'BooksAdjustmentsJournal.dependencies (debts, loan_payments, '
            'debt_interest_adjustments, lent_loans...) never poke it',
      );
    });
  });
  group('Inferred repayments stored as fact', () {
    test('L6 a SACCO check-off loan gets no repayment rows without evidence '
        '(or they are marked inferred)', () async {
      final sacco = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Example SACCO',
              type: AccountType.sacco,
              openingDate: DateTime.utc(2026),
            ),
          );
      final debt = await db
          .into(db.debts)
          .insert(
            DebtsCompanion.insert(
              lender: 'Example SACCO',
              type: DebtType.saccoLoan,
              startingBalanceMinor: 12000000,
              minimumPaymentMinor: const Value(1000000),
            ),
          );
      await db
          .into(db.saccoDetails)
          .insert(
            SaccoDetailsCompanion.insert(
              accountId: Value(sacco),
              loanDebtId: Value(debt),
              checkOff: const Value(true),
              checkOffDay: const Value(25),
              checkOffFrom: Value(DateTime.utc(2026, 9)),
            ),
          );
      // Owner decision (23 Dec 2026): the app no longer writes check-off
      // repayments from the schedule at all (takeCheckOffs is gone), so the
      // Debts read writes nothing.
      final register = (await debts.debts(today: today)).single.balanceMinor;
      final rows = await db.select(db.loanPayments).get();
      final taken = rows.length;
      expect(
        taken,
        0,
        reason:
            '$taken loan_payments rows (${rows.map((r) => r.amountMinor)}) '
            'written from the schedule alone, with no salary line or '
            'statement as evidence and no column marking them inferred; '
            'the register now says $register owed while the journal moved '
            'nothing',
      );
    });
  });
}
