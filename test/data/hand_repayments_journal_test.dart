// L1, L2, L4 (fixed): a repayment recorded by hand, and money paid back
// beyond what was lent, move the journal as they move Lent and borrowed.
// Synthetic data only.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/lending_repository.dart';
import 'package:pesaclarity/src/data/repositories/loan_links_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftTransactionsRepository transactions;
  late DriftLendingRepository lending;
  late DriftLoanLinksRepository links;
  late JournalRepository journal;
  late int account;
  final today = CalendarDate(2026, 12, 1);

  setUp(() async {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
    lending = DriftLendingRepository(db);
    links = DriftLoanLinksRepository(db);
    journal = JournalRepository(db);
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

  Future<int> move(int day, int amount, {required bool inflow}) =>
      transactions.add(
        TransactionsCompanion.insert(
          accountId: account,
          occurredAt: DateTime.utc(2026, 11, day, 9),
          amountMinor: amount,
          direction: inflow
              ? TransactionDirection.inflow
              : TransactionDirection.outflow,
          kind: Value(inflow ? TransactionKind.received : TransactionKind.sent),
          source: TransactionSource.sms,
          counterpartyName: const Value('EXAMPLE FRIEND'),
          receiptNo: Value('TXH${day}00$amount'),
        ),
      );

  Future<int> held(BookAccount a) async {
    await journal.sync();
    return (await journal.balances())[(a, 'KES')] ?? 0;
  }

  test('the principal of a hand repayment comes off Borrowed; its interest '
      'is Loan interest', () async {
    await links.borrow(await move(1, 10000000, inflow: true));
    final debt = (await db.select(db.debts).get()).single.id;
    await DriftDebtsRepository(db)
        .recordPayment(debt, DateTime.utc(2026, 11, 10), 2000000);
    await DriftDebtsRepository(db).recordPayment(
      debt,
      DateTime.utc(2026, 11, 20),
      1000000,
      interestMinor: 100000,
    );
    final owed = (await DriftDebtsRepository(db).debts(today: today))
        .single
        .balanceMinor;
    expect(owed, 7100000);
    expect(await held(BookAccount.borrowed), owed);
    expect(await journal.unbalanced(), isEmpty);
  });

  test('a hand repayment of money lent comes off Owed to you, and later '
      'money in pays only what is left', () async {
    final loan = await links.lend(
      await move(1, 1000000, inflow: false),
      person: 'Example Friend',
      amountMinor: 1000000,
      lentOn: CalendarDate(2026, 11, 1),
    );
    await lending.recordPayment(loan, DateTime.utc(2026, 11, 5), 400000);
    expect(await held(BookAccount.owedToYou), 600000);
    // 7,000 back: 6,000 pays it off, 1,000 waits to be named (Not yet
    // sorted).
    expect(await links.paidBack(await move(20, 700000, inflow: true)), isTrue);
    expect((await lending.lent()).single.outstandingAt(today), 0);
    expect(await held(BookAccount.owedToYou), 0);
    expect(await held(BookAccount.notYetSorted), 100000);
    expect(await journal.unbalanced(), isEmpty);
  });

  test('a hand repayment recorded after the money in moves the journal '
      'too', () async {
    final loan = await links.lend(
      await move(1, 1000000, inflow: false),
      person: 'Example Friend',
      amountMinor: 1000000,
      lentOn: CalendarDate(2026, 11, 1),
    );
    expect(await links.paidBack(await move(20, 1000000, inflow: true)), isTrue);
    expect(await held(BookAccount.owedToYou), 0);
    // Recorded later, dated before: Lent counts it first, so the money in
    // paid only 6,000 of the loan.
    await lending.recordPayment(loan, DateTime.utc(2026, 11, 5), 400000);
    expect((await lending.lent()).single.outstandingAt(today), 0);
    expect(await held(BookAccount.owedToYou), 0);
    expect(await held(BookAccount.notYetSorted), 400000);
  });

  test('a loan by hand, with no payment behind it, opens in the journal '
      'and takes its repayment by hand', () async {
    final loan = await lending.add(
      person: 'Example Friend',
      amountMinor: 1000000,
      lentOn: CalendarDate(2026, 11, 1),
    );
    await lending.recordPayment(loan, DateTime.utc(2026, 11, 5), 400000);
    // Encoded the defect (D14): the journal's Owed to you held nothing for
    // a loan of 10,000 with 6,000 still owed, because no loan opened in
    // the journal. It now opens (doc 20 §8.3, "Loan openings": Owed to you
    // rises by the opening), so the account holds the 10,000 lent less the
    // 4,000 paid back by hand: 6,000. What any screen shows is unchanged:
    // Lent and borrowed showed 6,000 before and shows 6,000 now.
    expect(await held(BookAccount.owedToYou), 600000);
    expect((await lending.lent()).single.status(today).remainingMinor, 600000);
  });
}
