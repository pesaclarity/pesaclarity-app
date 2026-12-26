// DB-1, DB-2 (D9): a loan repayment recorded by hand and the message that
// carried the same money are one payment. Linked, the transaction counts
// and the hand record is skipped by every reader (Debts, Lent and
// borrowed, Books, Loan interest), so the register and the journal agree
// and no money appears from Opening balances. Figures worked out by hand
// from synthetic events.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/debts_repository.dart';
import 'package:pesaclarity/src/data/repositories/hand_repayment_links.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/lending_repository.dart';
import 'package:pesaclarity/src/data/repositories/loan_links_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/categories/default_categories.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  late DriftTransactionsRepository transactions;
  late DriftDebtsRepository debts;
  late DriftLendingRepository lending;
  late DriftLoanLinksRepository links;
  late HandRepaymentLinks handLinks;
  late JournalRepository journal;
  late int kcb;
  final today = CalendarDate(2026, 12, 1);

  setUp(() async {
    db = openTestDatabase();
    transactions = DriftTransactionsRepository(db);
    debts = DriftDebtsRepository(db);
    lending = DriftLendingRepository(db);
    links = DriftLoanLinksRepository(db);
    handLinks = HandRepaymentLinks(db);
    journal = JournalRepository(db);
    kcb = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'EXAMPLE KCB',
            type: AccountType.bank,
            openingDate: DateTime(2026),
          ),
        );
  });

  tearDown(() => db.close());

  var receipt = 0;
  Future<int> move(DateTime at, int amount, {required bool inflow}) =>
      transactions.add(
        TransactionsCompanion.insert(
          accountId: kcb,
          occurredAt: at,
          amountMinor: amount,
          direction: inflow
              ? TransactionDirection.inflow
              : TransactionDirection.outflow,
          kind: Value(inflow ? TransactionKind.received : TransactionKind.sent),
          source: TransactionSource.sms,
          counterpartyName: const Value('EXAMPLE FRIEND'),
          receiptNo: Value('TXL${receipt++}'),
        ),
      );

  Future<int> held(BookAccount a) async {
    await journal.sync();
    return (await journal.balances())[(a, 'KES')] ?? 0;
  }

  Future<int> owed() async =>
      (await debts.debts(today: today)).single.balanceMinor;

  /// A 100,000 loan from a friend into KCB, on 1 Nov.
  Future<int> borrowed() async {
    await links.borrow(
      await move(DateTime(2026, 11, 1, 10), 10000000, inflow: true),
    );
    return (await db.select(db.debts).get()).single.id;
  }

  test('(a) the same day: a 10,000 hand record and its 10,000 message are '
      'one repayment, 90,000 owed in Debts and the journal', () async {
    final debt = await borrowed();
    await debts.recordPayment(debt, DateTime(2026, 11, 10, 9), 1000000);
    final sms = await move(DateTime(2026, 11, 10, 18), 1000000, inflow: false);
    expect(await links.payBack(sms), isTrue);

    expect(await owed(), 9000000);
    expect(await held(BookAccount.borrowed), 9000000);
    // No money from outside the books: the hand record posts nothing.
    expect(await held(BookAccount.openingBalances), 0);
    expect(await held(BookAccount.money(kcb)), 9000000);
    expect(await journal.unbalanced(), isEmpty);
    final hand = await db.select(db.loanPayments).getSingle();
    expect(hand.transactionId, sms);
  });

  test('the hand record typed after its message is linked too', () async {
    final debt = await borrowed();
    final sms = await move(DateTime(2026, 11, 10, 8), 1000000, inflow: false);
    expect(await links.payBack(sms), isTrue);
    await debts.recordPayment(debt, DateTime(2026, 11, 10, 20), 1000000);
    expect(await owed(), 9000000);
    expect(await held(BookAccount.borrowed), 9000000);
    expect(await held(BookAccount.openingBalances), 0);
  });

  test('(b) across midnight: not linked on its own, offered as a '
      'suggestion; linked by the person, counted once', () async {
    final debt = await borrowed();
    await debts.recordPayment(debt, DateTime(2026, 11, 10, 23, 30), 1000000);
    final sms = await move(
      DateTime(2026, 11, 11, 0, 30),
      1000000,
      inflow: false,
    );
    expect(await links.payBack(sms), isTrue);

    // Two payments until the person says otherwise, in both places alike.
    expect(await owed(), 8000000);
    expect(await held(BookAccount.borrowed), 8000000);
    final [suggestion] = await handLinks.suggestions();
    final hand = await db.select(db.loanPayments).getSingle();
    expect(suggestion.paymentId, hand.id);
    expect(suggestion.transactionId, sms);

    await handLinks.link(hand.id, sms);
    expect(await owed(), 9000000);
    expect(await held(BookAccount.borrowed), 9000000);
    expect(await held(BookAccount.openingBalances), 0);
    expect(await handLinks.suggestions(), isEmpty);

    // Undone: two payments again.
    await handLinks.unlink(hand.id);
    expect(await owed(), 8000000);
    expect(await held(BookAccount.borrowed), 8000000);
  });

  test('a message four days away is not suggested', () async {
    final debt = await borrowed();
    await debts.recordPayment(debt, DateTime(2026, 11, 10, 12), 1000000);
    await links.payBack(
      await move(DateTime(2026, 11, 14, 13), 1000000, inflow: false),
    );
    expect(await handLinks.suggestions(), isEmpty);
  });

  test('(c) money lent: 4,000 by hand and the same 4,000 in leave 6,000 '
      'owed, in Lent and borrowed and in Owed to you', () async {
    final loan = await links.lend(
      await move(DateTime(2026, 11, 1, 10), 1000000, inflow: false),
      person: 'Example Friend',
      amountMinor: 1000000,
      lentOn: CalendarDate(2026, 11, 1),
    );
    await lending.recordPayment(loan, DateTime(2026, 11, 5, 9), 400000);
    expect(
      await links.paidBack(
        await move(DateTime(2026, 11, 5, 19), 400000, inflow: true),
      ),
      isTrue,
    );

    expect((await lending.lent()).single.outstandingAt(today), 600000);
    expect(await held(BookAccount.owedToYou), 600000);
    expect(await held(BookAccount.openingBalances), 0);
    expect(await held(BookAccount.notYetSorted), 0);
    // 10,000 out, 4,000 back in.
    expect(await held(BookAccount.money(kcb)), -600000);
  });

  test('(d) the interest typed by hand counts once, on the message', () async {
    final debt = await borrowed();
    await debts.recordPayment(
      debt,
      DateTime(2026, 11, 10, 9),
      1000000,
      interestMinor: 200000,
    );
    final sms = await move(DateTime(2026, 11, 10, 18), 1000000, inflow: false);
    expect(await links.payBack(sms), isTrue);

    // 10,000 paid: 2,000 interest, 8,000 off what is owed.
    expect(await owed(), 9200000);
    expect(await held(BookAccount.borrowed), 9200000);
    final interest = await (db.select(
      db.categories,
    )..where((c) => c.key.equals(loanInterestCategoryKey))).getSingle();
    expect(
      await held(BookAccount.category(interest.id, income: false)),
      200000,
    );
    expect(await held(BookAccount.openingBalances), 0);
    expect(
      await handPaymentInterest(
        db,
        from: DateTime(2026, 11),
        to: DateTime(2026, 12),
      ),
      isEmpty,
    );
  });

  test(
    'two hand records and one message: neither is linked on its own',
    () async {
      final debt = await borrowed();
      await debts.recordPayment(debt, DateTime(2026, 11, 10, 9), 500000);
      await debts.recordPayment(debt, DateTime(2026, 11, 10, 11), 500000);
      await links.payBack(
        await move(DateTime(2026, 11, 10, 12), 500000, inflow: false),
      );
      expect(
        (await db.select(db.loanPayments).get()).map((p) => p.transactionId),
        [null, null],
      );
      // All three count, in both places alike, until the person links one.
      expect(await owed(), 8500000);
      expect(await held(BookAccount.borrowed), 8500000);
      expect(await handLinks.suggestions(), hasLength(2));
    },
  );

  test(
    'the message unlinked from the debt: the hand record counts again',
    () async {
      final debt = await borrowed();
      await debts.recordPayment(debt, DateTime(2026, 11, 10, 9), 1000000);
      final sms = await move(
        DateTime(2026, 11, 10, 18),
        1000000,
        inflow: false,
      );
      await links.payBack(sms);
      expect(await owed(), 9000000);
      await links.unlink(sms);
      expect(
        (await db.select(db.loanPayments).getSingle()).transactionId,
        isNull,
      );
      // Debts counts the hand record on its own again. (How the message
      // is filed once unlinked is left to the person, as before.)
      expect(await owed(), 9000000);
    },
  );
}
