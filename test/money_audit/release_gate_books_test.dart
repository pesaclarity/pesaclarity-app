import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/consulting_journal.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

// Release gate §1: foreign-currency client credit, refunds and credit
// applied, posted into the space journal and asserted as balances per
// currency and in KES. Synthetic data only.
void main() {
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late JournalRepository journal;
  final at = DateTime.utc(2026, 11, 1, 9);
  var drafts = 0;

  const loss = BookAccount.fixed(BookAccountKind.realisedFxLoss);
  const toMatch = BookAccount.fixed(BookAccountKind.paymentsToMatch);
  const credit = BookAccount.fixed(BookAccountKind.clientCredit);
  const transit = BookAccount.moneyInTransit;

  Future<void> setUpSpace(SpaceKind kind) async {
    db = openTestDatabase();
    await db.becomeSpace(kind);
    repo = ConsultingBillingRepository(db);
    journal = JournalRepository(db, clock: () => DateTime.utc(2026, 12, 2));
  }

  Future<int> invoice({String currency = 'EUR', int dayMinor = 100000}) async {
    final client = await repo.addClient(
      name: 'Northwind Sample',
      defaultCurrency: currency,
      at: at,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: dayMinor,
      currency: currency,
      effectiveFrom: CalendarDate(2026, 1, 1),
      at: at,
    );
    await repo.logTime(
      clientId: client,
      date: CalendarDate(2026, 10, 2),
      minutes: 480,
      task: 'Advisory',
      at: at,
    );
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: CalendarDate(2026, 10, 31),
      requestId: 'inv-$currency-${++drafts}',
      at: at,
      reference: 'KES',
    );
    if (currency != 'KES') {
      await repo.confirmRates(
        id,
        fees: RateChoice(
          from: currency,
          to: 'KES',
          rateMicros: 147340000,
          source: RateSource.manual,
          effectiveFrom: CalendarDate(2026, 10, 31),
        ),
        at: at,
      );
    }
    await repo.issue(id, on: CalendarDate(2026, 10, 31));
    return id;
  }

  /// Balances per currency, debit positive, as stored.
  Future<int> raw(BookAccount a, String currency) async {
    var sum = 0;
    for (final p in await db.select(db.postings).get()) {
      if (p.account == a.key && p.currency == currency) sum += p.amountMinor;
    }
    return sum;
  }

  /// Functional (KES) balance, debit positive, as the Books read it.
  Future<int> kes(BookAccount a) async {
    final entries = await journal.entries(
      converter: const CurrencyConverter(base: 'KES', ownRates: {'EUR': 0.1}),
    );
    var sum = 0;
    for (final e in entries) {
      for (final l in e.lines) {
        if (l.account == a) sum += l.amountMinor;
      }
    }
    return sum;
  }

  group('release gate §1 (business space)', () {
    setUp(() => setUpSpace(SpaceKind.business));
    tearDown(() => db.close());

    test(
      'EUR overpayment of a EUR invoice: credit at carrying, no gap',
      () async {
        final id = await invoice();
        // EUR 1,050 arrives for EUR 1,000 owed: EUR 50 is client credit.
        await repo.recordPayment(
          id,
          on: CalendarDate(2026, 11, 20),
          at: at,
          paidMinor: 100000,
          receivedMinor: 105000,
          receivedCurrency: 'EUR',
          overpaidMinor: 5000,
        );
        final credits = await repo.creditBooks();
        expect(credits.gaps, isEmpty);
        await journal.sync();
        expect(await journal.unbalanced(), isEmpty);
        expect(await raw(transit, 'EUR'), 0);
        // EUR 50 at the invoice's 147.34: KES 7,367.00.
        expect(await raw(credit, 'EUR'), -5000);
        expect(await raw(BookAccount.owedToYou, 'EUR'), 0);
        // Unlinked: the whole EUR 1,050 waits in Payments to match.
        expect(await raw(toMatch, 'EUR'), 105000);
        expect(await kes(credit), -736700);
      },
    );

    test(
      'EUR credit refunded: no gap, credit cleared in EUR and KES',
      () async {
        final id = await invoice();
        await repo.recordPayment(
          id,
          on: CalendarDate(2026, 11, 20),
          at: at,
          paidMinor: 100000,
          receivedMinor: 105000,
          receivedCurrency: 'EUR',
          overpaidMinor: 5000,
        );
        final client = (await repo.invoice(id)).clientId!;
        await repo.refundClientCredit(
          client,
          amountMinor: 5000,
          currency: 'EUR',
          on: CalendarDate(2026, 11, 25),
          at: at,
        );
        expect((await repo.creditBooks()).gaps, isEmpty);
        await journal.sync();
        expect(await journal.unbalanced(), isEmpty);
        expect(await raw(credit, 'EUR'), 0);
        expect(await kes(credit), 0);
        expect(await repo.creditBalance(client, 'EUR'), 0);
      },
    );

    test('EUR credit applied to a EUR invoice at another rate', () async {
      final id = await invoice();
      await repo.recordPayment(
        id,
        on: CalendarDate(2026, 11, 20),
        at: at,
        paidMinor: 100000,
        receivedMinor: 105000,
        receivedCurrency: 'EUR',
        overpaidMinor: 5000,
      );
      final client = (await repo.invoice(id)).clientId!;
      // A second invoice, EUR 1,000 at 150.00.
      await repo.logTime(
        clientId: client,
        date: CalendarDate(2026, 11, 3),
        minutes: 480,
        task: 'Advisory',
        at: at,
      );
      final second = await repo.draftForPeriod(
        clientId: client,
        from: CalendarDate(2026, 11, 1),
        to: CalendarDate(2026, 11, 30),
        requestId: 'inv-nov',
        at: at,
        reference: 'KES',
      );
      await repo.confirmRates(
        second,
        fees: RateChoice(
          from: 'EUR',
          to: 'KES',
          rateMicros: 150000000,
          source: RateSource.manual,
          effectiveFrom: CalendarDate(2026, 11, 30),
        ),
        at: at,
      );
      await repo.issue(second, on: CalendarDate(2026, 11, 30));
      await repo.applyClientCredit(
        second,
        amountMinor: 5000,
        on: CalendarDate(2026, 12, 1),
        at: at,
      );
      await journal.sync();
      expect(await journal.unbalanced(), isEmpty);
      // Credit fully used: nothing left in EUR or in KES.
      expect(await raw(credit, 'EUR'), 0);
      expect(await kes(credit), 0);
      // Held at 147.34 (KES 7,367), relieved at 150.00 (KES 7,500):
      // KES 133.00 realised loss.
      expect(await kes(loss), 13300);
    });
  });

  group('multi-invoice payment allocation (business space)', () {
    setUp(() => setUpSpace(SpaceKind.business));
    tearDown(() => db.close());

    late int bank;

    Future<int> moneyIn(int minor) async {
      bank = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Sample Bank',
              type: AccountType.bank,
              openingDate: DateTime.utc(2026, 10),
            ),
          );
      return db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: bank,
              occurredAt: DateTime.utc(2026, 11, 20, 8),
              amountMinor: minor,
              direction: TransactionDirection.inflow,
              source: TransactionSource.manual,
            ),
          );
    }

    /// Two KES invoices of one client, KES 60,000 each.
    Future<(int, int)> twoInvoices() async {
      final a = await invoice(currency: 'KES', dayMinor: 6000000);
      final client = (await repo.invoice(a)).clientId!;
      await repo.logTime(
        clientId: client,
        date: CalendarDate(2026, 11, 3),
        minutes: 480,
        task: 'Advisory',
        at: at,
      );
      final b = await repo.draftForPeriod(
        clientId: client,
        from: CalendarDate(2026, 11, 1),
        to: CalendarDate(2026, 11, 30),
        requestId: 'inv-nov',
        at: at,
        reference: 'KES',
      );
      await repo.issue(b, on: CalendarDate(2026, 11, 5));
      return (a, b);
    }

    test('one receipt pays two invoices of one client, atomically', () async {
      final (a, b) = await twoInvoices();
      final t = await moneyIn(12000000);
      await repo.payInvoices(
        transactionId: t,
        parts: {a: 6000000, b: 6000000},
        on: CalendarDate(2026, 11, 20),
        at: at,
      );
      await journal.sync();
      expect(await journal.unbalanced(), isEmpty);
      expect(await raw(BookAccount.owedToYou, 'KES'), 0);
      expect(await raw(BookAccount.money(bank), 'KES'), 12000000);
      expect(await raw(toMatch, 'KES'), 0);
      expect((await repo.paymentsOf(a)).single.transactionId, t);
      expect((await repo.paymentsOf(b)).single.transactionId, t);
      // A retry with the same parts changes nothing.
      await repo.payInvoices(
        transactionId: t,
        parts: {a: 6000000, b: 6000000},
        on: CalendarDate(2026, 11, 20),
        at: at,
      );
      expect(await repo.paymentsOf(a), hasLength(1));
    });

    test('beyond the receipt: refused, nothing kept', () async {
      final (a, b) = await twoInvoices();
      final t = await moneyIn(11000000);
      await expectLater(
        repo.payInvoices(
          transactionId: t,
          parts: {a: 6000000, b: 6000000},
          on: CalendarDate(2026, 11, 20),
          at: at,
        ),
        throwsA(isA<AllocationExceedsTransaction>()),
      );
      expect(await repo.paymentsOf(a), isEmpty);
      expect(await repo.paymentsOf(b), isEmpty);
    });

    test(
      'recordPayment links a second invoice to the rest of a receipt',
      () async {
        final (a, b) = await twoInvoices();
        final t = await moneyIn(12000000);
        await repo.recordPayment(
          a,
          on: CalendarDate(2026, 11, 20),
          at: at,
          paidMinor: 6000000,
          transactionId: t,
        );
        // The receipt still has KES 60,000 to give: it is still offered.
        final offered = await repo.receiptCandidates(
          b,
          around: CalendarDate(2026, 11, 20),
        );
        expect(offered.single.transactionId, t);
        expect(offered.single.amountMinor, 6000000);
        await repo.recordPayment(
          b,
          on: CalendarDate(2026, 11, 20),
          at: at,
          paidMinor: 6000000,
          transactionId: t,
        );
        await journal.sync();
        expect(await raw(BookAccount.owedToYou, 'KES'), 0);
        expect(await raw(BookAccount.money(bank), 'KES'), 12000000);
        expect(
          await repo.receiptCandidates(b, around: CalendarDate(2026, 11, 20)),
          isEmpty,
        );
      },
    );

    test('another client cannot share the receipt', () async {
      final (a, _) = await twoInvoices();
      final other = await invoice(currency: 'KES', dayMinor: 1000000);
      final t = await moneyIn(12000000);
      await expectLater(
        repo.payInvoices(
          transactionId: t,
          parts: {a: 6000000, other: 1000000},
          on: CalendarDate(2026, 11, 20),
          at: at,
        ),
        throwsStateError,
      );
    });

    test('classification after matching, unlinking and reversal', () async {
      final (a, b) = await twoInvoices();
      final income = (await (db.select(
        db.categories,
      )..where((c) => c.type.equalsValue(CategoryType.income))).get()).first;
      final sales = BookAccount.category(income.id, income: true);
      final t = await moneyIn(12000000);
      await (db.update(db.transactions)..where((r) => r.id.equals(t))).write(
        TransactionsCompanion(categoryOverrideId: Value(income.id)),
      );
      await journal.sync();
      // Not linked yet: the receipt is income as categorised.
      expect(await raw(sales, 'KES'), -12000000);

      // Recorded unlinked, then matched: income replaced, cash once.
      await repo.recordPayment(
        a,
        on: CalendarDate(2026, 11, 20),
        at: at,
        paidMinor: 6000000,
      );
      final p = (await repo.paymentsOf(a)).single;
      await repo.matchPayment(p.id, transactionId: t, at: at);
      await repo.recordPayment(
        b,
        on: CalendarDate(2026, 11, 20),
        at: at,
        paidMinor: 6000000,
        transactionId: t,
      );
      await journal.sync();
      expect(await journal.unbalanced(), isEmpty);
      expect(await raw(sales, 'KES'), 0);
      expect(await raw(BookAccount.money(bank), 'KES'), 12000000);
      expect(await raw(toMatch, 'KES'), 0);
      expect(await raw(BookAccount.owedToYou, 'KES'), 0);

      // B's part unlinked (reversed with a reason): B is owed again and
      // that part of the receipt is income as categorised; nothing lost.
      final linkedB = (await repo.paymentsOf(b)).single;
      await repo.reversePayment(
        [linkedB.id],
        on: CalendarDate(2026, 11, 22),
        reason: 'Wrong invoice',
        at: at,
      );
      await journal.sync();
      expect(await journal.unbalanced(), isEmpty);
      expect(await raw(sales, 'KES'), -6000000);
      expect(await raw(BookAccount.owedToYou, 'KES'), 6000000);
      expect(await raw(BookAccount.money(bank), 'KES'), 12000000);
      expect(await repo.paymentsOf(b), hasLength(2)); // Original kept.
    });
  });

  group('reimbursement end to end (business space)', () {
    setUp(() => setUpSpace(SpaceKind.business));
    tearDown(() => db.close());

    const recoverable = BookAccount.fixed(
      BookAccountKind.recoverableFromClients,
    );

    test(
      'on behalf: supplier paid, invoiced, settled; never an expense',
      () async {
        final bank = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                name: 'Sample Bank',
                type: AccountType.bank,
                openingDate: DateTime.utc(2026, 10),
              ),
            );
        final spend = (await (db.select(
          db.categories,
        )..where((c) => c.type.equalsValue(CategoryType.expense))).get()).first;
        final income = (await (db.select(
          db.categories,
        )..where((c) => c.type.equalsValue(CategoryType.income))).get()).first;
        final client = await repo.addClient(
          name: 'Northwind Sample',
          defaultCurrency: 'KES',
          at: at,
        );
        await repo.addDayRate(
          clientId: client,
          amountMinor: 5000000,
          currency: 'KES',
          effectiveFrom: CalendarDate(2026, 1, 1),
          at: at,
        );
        await repo.logTime(
          clientId: client,
          date: CalendarDate(2026, 10, 2),
          minutes: 480,
          task: 'Advisory',
          at: at,
        );
        // 1. The supplier is paid KES 10,000 from the bank, filed as spending.
        final paid = await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                accountId: bank,
                occurredAt: DateTime.utc(2026, 10, 6, 8),
                amountMinor: 1000000,
                direction: TransactionDirection.outflow,
                source: TransactionSource.manual,
                categoryOverrideId: Value(spend.id),
              ),
            );
        final e = await repo.addExpense(
          clientId: client,
          supplier: 'Supplier A',
          spentOn: CalendarDate(2026, 10, 6),
          amountMinor: 1000000,
          currency: 'KES',
          at: at,
        );
        await repo.approveExpense(e, amountMinor: 1000000, currency: 'KES');
        await repo.setExpenseBasis(e, 'on_behalf');
        await repo.linkExpensePayment(e, transactionId: paid);
        await journal.sync();
        expect(await journal.unbalanced(), isEmpty);
        final cost = BookAccount.category(spend.id, income: false);
        expect(await raw(cost, 'KES'), 0, reason: 'never an expense');
        expect(await raw(recoverable, 'KES'), 1000000);
        expect(await raw(BookAccount.money(bank), 'KES'), -1000000);
        expect(await raw(toMatch, 'KES'), 0);

        // 2. Invoiced with the reimbursement line: Recoverable is cleared.
        final id = await repo.draftForPeriod(
          clientId: client,
          from: CalendarDate(2026, 10, 1),
          to: CalendarDate(2026, 10, 31),
          requestId: 'oct-reimb',
          at: at,
          reference: 'KES',
        );
        await repo.issue(id, on: CalendarDate(2026, 10, 31));
        await journal.sync();
        expect(await raw(recoverable, 'KES'), 0);
        expect(await raw(BookAccount.owedToYou, 'KES'), 6000000);
        expect((await repo.booksOf(id)).gaps, isEmpty);

        // 3. Settled by a linked receipt filed as income: cash once.
        final got = await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                accountId: bank,
                occurredAt: DateTime.utc(2026, 11, 20, 8),
                amountMinor: 6000000,
                direction: TransactionDirection.inflow,
                source: TransactionSource.manual,
                categoryOverrideId: Value(income.id),
              ),
            );
        await repo.recordPayment(
          id,
          on: CalendarDate(2026, 11, 20),
          at: at,
          paidMinor: 6000000,
          transactionId: got,
        );
        await journal.sync();
        expect(await journal.unbalanced(), isEmpty);
        expect(await raw(BookAccount.owedToYou, 'KES'), 0);
        expect(await raw(recoverable, 'KES'), 0);
        expect(await raw(BookAccount.money(bank), 'KES'), 5000000);
        expect(
          await raw(BookAccount.category(income.id, income: true), 'KES'),
          0,
        );
        expect(await raw(cost, 'KES'), 0);
        const fees = BookAccount.fixed(BookAccountKind.professionalFees);
        expect(await raw(fees, 'KES'), -5000000);
        expect(await raw(toMatch, 'KES'), 0);
      },
    );
  });

  group('reimbursement across currencies (business space)', () {
    setUp(() => setUpSpace(SpaceKind.business));
    tearDown(() => db.close());

    const recoverable = BookAccount.fixed(
      BookAccountKind.recoverableFromClients,
    );

    test('USD 263.35 paid, EUR 249.39 recovered: each currency clears, the '
        'difference stays to resolve', () async {
      final usd = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Sample USD card',
              type: AccountType.bank,
              openingDate: DateTime.utc(2026, 10),
              currency: const Value('USD'),
            ),
          );
      final client = await repo.addClient(
        name: 'Northwind Sample',
        defaultCurrency: 'EUR',
        at: at,
      );
      await repo.addDayRate(
        clientId: client,
        amountMinor: 6000,
        currency: 'EUR',
        effectiveFrom: CalendarDate(2026, 1, 1),
        at: at,
      );
      await repo.logTime(
        clientId: client,
        date: CalendarDate(2026, 10, 2),
        minutes: 480,
        task: 'Advisory',
        at: at,
      );
      // Paid at KES 129.00 per USD: one KES bought USD 0.007752.
      final paid = await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              accountId: usd,
              occurredAt: DateTime.utc(2026, 10, 6, 8),
              amountMinor: 26335,
              currency: const Value('USD'),
              direction: TransactionDirection.outflow,
              source: TransactionSource.manual,
              fxRateMicros: const Value(7752),
              fxRateCurrency: const Value('KES'),
            ),
          );
      final e = await repo.addExpense(
        clientId: client,
        supplier: 'Supplier A',
        spentOn: CalendarDate(2026, 10, 6),
        amountMinor: 26335,
        currency: 'USD',
        at: at,
      );
      await repo.approveExpense(e, amountMinor: 24939, currency: 'EUR');
      await repo.setExpenseBasis(e, 'on_behalf');
      await repo.linkExpensePayment(e, transactionId: paid);
      final id = await repo.draftForPeriod(
        clientId: client,
        from: CalendarDate(2026, 10, 1),
        to: CalendarDate(2026, 10, 31),
        requestId: 'oct-usd',
        at: at,
        reference: 'KES',
      );
      await repo.confirmRates(
        id,
        fees: RateChoice(
          from: 'EUR',
          to: 'KES',
          rateMicros: 147340000,
          source: RateSource.manual,
          effectiveFrom: CalendarDate(2026, 10, 31),
        ),
        at: at,
      );
      await repo.issue(id, on: CalendarDate(2026, 10, 31));
      await journal.sync();
      expect(await journal.unbalanced(), isEmpty);
      expect(await raw(recoverable, 'USD'), 0);
      expect(await raw(recoverable, 'EUR'), 0);
      // USD 263.35 at 129.00 = KES 33,972.15 paid (one KES bought
      // 0.007752 USD: 1/0.007752 = 128.9990); EUR 249.39 at 147.34 =
      // KES 36,745.12 recovered.
      final gaps = await ConsultingJournal(db).gaps();
      expect(gaps.single.gap.source, 'expense:$e');
      expect(await raw(recoverable, 'KES'), isNot(0));
      expect(
        await raw(recoverable, 'KES'),
        3397188 - 3674512,
        reason: 'paid less recovered, in KES, left to resolve',
      );
    });
  });

  group('posting gaps collected (business space)', () {
    setUp(() => setUpSpace(SpaceKind.business));
    tearDown(() => db.close());

    test('withholding with no KES certificate amount is a gap on its '
        'invoice', () async {
      final id = await invoice();
      await repo.recordPayment(
        id,
        on: CalendarDate(2026, 11, 20),
        at: at,
        paidMinor: 95000,
        withheldMinor: 5000,
        receivedMinor: 14000000,
        receivedCurrency: 'KES',
      );
      final gaps = await ConsultingJournal(db).gaps();
      expect(gaps.single.invoiceId, id);
      expect(gaps.single.gap.reason, contains('certificate'));
    });

    test('a Personal space has none', () async {
      await db.close();
      await setUpSpace(SpaceKind.personal);
      expect(await ConsultingJournal(db).gaps(), isEmpty);
    });
  });
}
