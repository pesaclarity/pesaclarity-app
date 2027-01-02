import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/consulting/billing/books_posting.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

// Doc 18 §6, §7.3, §9, §10 and §12 (approved 2026-12-14): the consulting
// Books posted into the space journal, once, with deterministic
// identities, asserted as account balances per currency and in KES.
// Synthetic data only.
void main() {
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late JournalRepository journal;
  late int bank;
  late int salesCategory;
  final at = DateTime.utc(2026, 11, 1, 9);

  const fees = BookAccount.fixed(BookAccountKind.professionalFees);
  const gain = BookAccount.fixed(BookAccountKind.realisedFxGain);
  const loss = BookAccount.fixed(BookAccountKind.realisedFxLoss);
  const toMatch = BookAccount.fixed(BookAccountKind.paymentsToMatch);
  const credit = BookAccount.fixed(BookAccountKind.clientCredit);
  const released = BookAccount.fixed(BookAccountKind.clientCreditReleased);
  const transit = BookAccount.moneyInTransit;

  Future<void> setUpSpace(SpaceKind kind) async {
    db = openTestDatabase();
    await db.becomeSpace(kind);
    repo = ConsultingBillingRepository(db);
    journal = JournalRepository(db, clock: () => DateTime.utc(2026, 12, 2));
    bank = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Sample Bank',
            type: AccountType.bank,
            openingDate: DateTime.utc(2026, 10),
          ),
        );
    salesCategory = (await (db.select(
      db.categories,
    )..where((c) => c.type.equalsValue(CategoryType.income))).get()).first.id;
  }

  /// Money in: [minor] KES on [day] November, categorised as income.
  Future<int> moneyIn(int minor, int day) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          accountId: bank,
          occurredAt: DateTime.utc(2026, 11, day, 8),
          amountMinor: minor,
          direction: TransactionDirection.inflow,
          source: TransactionSource.manual,
          categoryOverrideId: Value(salesCategory),
        ),
      );

  Future<int> invoice({
    String currency = 'EUR',
    int dayMinor = 100000,
    RateChoice? rate,
  }) async {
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
      requestId: 'inv-$currency',
      at: at,
      reference: 'KES',
    );
    if (currency != 'KES') {
      await repo.confirmRates(
        id,
        fees:
            rate ??
            RateChoice(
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

  Future<void> noResidue() async {
    expect(await journal.unbalanced(), isEmpty);
    for (final c in ['EUR', 'KES', 'USD']) {
      expect(await raw(transit, c), 0, reason: 'transit $c');
      expect(await raw(toMatch, c), 0, reason: 'to match $c');
    }
  }

  group('in a business space', () {
    setUp(() => setUpSpace(SpaceKind.business));

    test('golden: EUR 1,000 @147.34, KES 150,000 received', () async {
      final id = await invoice();
      final t = await moneyIn(15000000, 20);
      await journal.sync();
      // Before the link the money is income, as any money in.
      expect(
        await raw(BookAccount.category(salesCategory, income: true), 'KES'),
        -15000000,
      );
      await repo.recordPayment(
        id,
        on: CalendarDate(2026, 11, 20),
        at: at,
        paidMinor: 100000,
        transactionId: t,
        receivedMinor: 15000000,
        receivedCurrency: 'KES',
      );
      await journal.sync();
      await noResidue();
      expect(await raw(BookAccount.owedToYou, 'EUR'), 0);
      expect(await kes(BookAccount.owedToYou), 0);
      expect(await raw(BookAccount.money(bank), 'KES'), 15000000);
      // Revenue once, at the accounting rate; the cash adds none.
      expect(await raw(fees, 'EUR'), -100000);
      expect(await kes(fees), -14734000);
      expect(
        await raw(BookAccount.category(salesCategory, income: true), 'KES'),
        0,
      );
      expect(await raw(gain, 'KES'), -266000);
      expect(await raw(loss, 'KES'), 0);
      expect(await kes(transit), 0);
    });

    test('FX-3: the functional value is kept exactly, not rebuilt', () async {
      await invoice();
      await journal.sync();
      final eur = await (db.select(
        db.postings,
      )..where((p) => p.currency.equals('EUR'))).get();
      expect(eur, isNotEmpty);
      for (final p in eur) {
        expect(p.functionalMinor, isNotNull, reason: p.account);
        expect(p.functionalMinor, (p.amountMinor * 147.34).round());
      }
      expect(await kes(fees), -14734000);
      // A rate in millionths that no longer agrees does not move it. The
      // journal refuses edits; the test lifts that only to prove the read.
      await db.customStatement('DROP TRIGGER postings_never_edited');
      await db
          .update(db.postings)
          .write(const PostingsCompanion(rateMicros: Value(1)));
      expect(await kes(fees), -14734000);
    });

    test('FX-3: a posting from before version 106 reads its rate', () async {
      await invoice();
      await journal.sync();
      // As kept before 106: no functional value (edits lifted for the test).
      await db.customStatement('DROP TRIGGER postings_never_edited');
      await db
          .update(db.postings)
          .write(const PostingsCompanion(functionalMinor: Value(null)));
      expect(await kes(fees), -14734000);
    });

    test('FX-7: a rate typed the other way round converts exactly', () async {
      // 1 KES = 0.006787 EUR. Kept to six decimals as 1 EUR = 147.340504
      // KES, EUR 100,000 would be KES 14,734,050.40; exactly it is
      // 100,000 / 0.006787 = KES 14,734,050.39.
      final id = await invoice(
        dayMinor: 10000000,
        rate: RateChoice.entered(
          from: 'EUR',
          to: 'KES',
          text: '0.006787',
          inverse: true,
          effectiveFrom: CalendarDate(2026, 10, 31),
        ),
      );
      final snap = (await db.select(db.fxSnapshots).get()).single;
      expect(snap.rateMicros, 147340504);
      expect(snap.inverseRateMicros, 6787);
      expect((await repo.referenceAmounts(id)).fees, 1473405039);
      await journal.sync();
      expect(await kes(fees), -1473405039);
      await noResidue();
    });

    test(
      'FX-7: an inverse that no longer names the rate is not used',
      () async {
        final id = await invoice(
          dayMinor: 10000000,
          rate: RateChoice.entered(
            from: 'EUR',
            to: 'KES',
            text: '0.006787',
            inverse: true,
            effectiveFrom: CalendarDate(2026, 10, 31),
          ),
        );
        await db
            .update(db.fxSnapshots)
            .write(const FxSnapshotsCompanion(inverseRateMicros: Value(6788)));
        expect((await repo.referenceAmounts(id)).fees, 1473405040);
      },
    );

    test('posting is idempotent with deterministic identities', () async {
      final id = await invoice();
      final t = await moneyIn(15000000, 20);
      await repo.recordPayment(
        id,
        on: CalendarDate(2026, 11, 20),
        at: at,
        paidMinor: 100000,
        transactionId: t,
        receivedMinor: 15000000,
        receivedCurrency: 'KES',
      );
      await journal.sync();
      final first = await db.select(db.journalEntries).get();
      expect(await journal.sync(), isA<JournalSync>());
      await journal.rebuild();
      expect(await db.select(db.journalEntries).get(), hasLength(first.length));
      final memos = {
        for (final e in first)
          if (e.sourceKind == JournalSource.consulting) e.memo,
      };
      expect(memos, containsAll(['consulting/$id/issue:$id/EUR']));
      expect(memos.where((m) => m!.contains('/payment:')), hasLength(2));
    });

    test('same currency, categorised as income: revenue once', () async {
      final id = await invoice(currency: 'KES', dayMinor: 10000000);
      final t = await moneyIn(10000000, 20);
      await repo.recordPayment(
        id,
        on: CalendarDate(2026, 11, 20),
        at: at,
        paidMinor: 10000000,
        transactionId: t,
      );
      await journal.sync();
      await noResidue();
      expect(await raw(BookAccount.owedToYou, 'KES'), 0);
      expect(await raw(BookAccount.money(bank), 'KES'), 10000000);
      expect(await raw(fees, 'KES'), -10000000);
      expect(
        await raw(BookAccount.category(salesCategory, income: true), 'KES'),
        0,
      );
    });

    test('a reversed link gives the income back, nothing deleted', () async {
      final id = await invoice(currency: 'KES', dayMinor: 10000000);
      final t = await moneyIn(10000000, 20);
      await repo.recordPayment(
        id,
        on: CalendarDate(2026, 11, 20),
        at: at,
        paidMinor: 10000000,
        transactionId: t,
      );
      await journal.sync();
      final before = (await db.select(db.journalEntries).get()).length;
      final paid = (await repo.paymentsOf(id)).single;
      await repo.reverseAllocation(
        paid.id,
        on: CalendarDate(2026, 11, 22),
        reason: 'Linked to the wrong invoice',
        at: at,
      );
      await journal.sync();
      expect(
        (await db.select(db.journalEntries).get()).length,
        greaterThan(before),
      );
      expect(await journal.unbalanced(), isEmpty);
      expect(await raw(BookAccount.owedToYou, 'KES'), 10000000);
      expect(
        await raw(BookAccount.category(salesCategory, income: true), 'KES'),
        -10000000,
      );
      expect(await raw(toMatch, 'KES'), 0);
    });

    test('overpayment: KES 5,000 client credit, never income', () async {
      final id = await invoice();
      final t = await moneyIn(15500000, 20);
      await repo.recordPayment(
        id,
        on: CalendarDate(2026, 11, 20),
        at: at,
        paidMinor: 100000,
        transactionId: t,
        receivedMinor: 15000000,
        receivedCurrency: 'KES',
        overpaidMinor: 500000,
      );
      await journal.sync();
      await noResidue();
      final client = (await repo.invoice(id)).clientId!;
      expect(await repo.creditBalance(client, 'KES'), 500000);
      expect(await raw(credit, 'KES'), -500000);
      expect(await raw(BookAccount.money(bank), 'KES'), 15500000);
      expect(await raw(gain, 'KES'), -266000);
      expect(await raw(fees, 'EUR'), -100000);
      expect(
        await raw(BookAccount.category(salesCategory, income: true), 'KES'),
        0,
      );
      expect(await raw(released, 'KES'), 0);

      // A refund larger than the credit is refused.
      await expectLater(
        repo.refundClientCredit(
          client,
          amountMinor: 600000,
          currency: 'KES',
          on: CalendarDate(2026, 11, 25),
          at: at,
        ),
        throwsStateError,
      );
      // Release needs a reason; with one, it is the only way to income.
      await expectLater(
        repo.releaseClientCredit(
          client,
          amountMinor: 100000,
          currency: 'KES',
          on: CalendarDate(2026, 11, 25),
          at: at,
          reason: ' ',
          approvedAt: at,
        ),
        throwsArgumentError,
      );
      await repo.refundClientCredit(
        client,
        amountMinor: 400000,
        currency: 'KES',
        on: CalendarDate(2026, 11, 25),
        at: at,
      );
      await repo.releaseClientCredit(
        client,
        amountMinor: 100000,
        currency: 'KES',
        on: CalendarDate(2026, 11, 26),
        at: at,
        reason: 'Client confirmed in writing it is not to be returned',
        approvedAt: at,
      );
      await journal.sync();
      expect(await repo.creditBalance(client, 'KES'), 0);
      expect(await raw(credit, 'KES'), 0);
      expect(await raw(released, 'KES'), -100000);
      // The refund is unlinked so far: it waits in Payments to match.
      expect(await raw(toMatch, 'KES'), -400000);
    });

    test('credit applied to a second invoice clears it', () async {
      final first = await invoice(currency: 'KES', dayMinor: 10000000);
      final client = (await repo.invoice(first)).clientId!;
      await repo.recordUnappliedReceipt(
        client,
        amountMinor: 10000000,
        currency: 'KES',
        on: CalendarDate(2026, 11, 10),
        at: at,
      );
      await repo.applyClientCredit(
        first,
        amountMinor: 10000000,
        on: CalendarDate(2026, 11, 12),
        at: at,
      );
      await journal.sync();
      expect(await repo.creditBalance(client, 'KES'), 0);
      expect(await raw(credit, 'KES'), 0);
      expect(await raw(BookAccount.owedToYou, 'KES'), 0);
      expect(await raw(fees, 'KES'), -10000000);
      // The unapplied receipt is unlinked: confirmed, awaiting its match.
      expect(await raw(toMatch, 'KES'), 10000000);
      await expectLater(
        repo.applyClientCredit(
          first,
          amountMinor: 1,
          on: CalendarDate(2026, 11, 12),
          at: at,
        ),
        throwsStateError,
      );
    });

    test('a confirmed payment matched later: same Books, cash once', () async {
      final id = await invoice();
      await repo.recordPayment(
        id,
        on: CalendarDate(2026, 11, 20),
        at: at,
        paidMinor: 100000,
        receivedMinor: 15000000,
        receivedCurrency: 'KES',
      );
      await journal.sync();
      expect(await raw(toMatch, 'KES'), 15000000);
      final t = await moneyIn(15000000, 21);
      final p = (await repo.paymentsOf(id)).single;
      await repo.matchPayment(p.id, transactionId: t, at: at);
      await journal.sync();
      await noResidue();
      expect(await repo.paymentsOf(id), hasLength(3));
      expect(await raw(BookAccount.owedToYou, 'EUR'), 0);
      expect(await raw(BookAccount.money(bank), 'KES'), 15000000);
      expect(await raw(gain, 'KES'), -266000);
      expect(await raw(fees, 'EUR'), -100000);
      expect(
        await raw(BookAccount.category(salesCategory, income: true), 'KES'),
        0,
      );
    });

    test('one transaction across invoices, never beyond it', () async {
      final a = await invoice(currency: 'KES', dayMinor: 6000000);
      final t = await moneyIn(10000000, 20);
      await repo.recordPayment(
        a,
        on: CalendarDate(2026, 11, 20),
        at: at,
        paidMinor: 6000000,
        transactionId: t,
      );
      final client = (await repo.invoice(a)).clientId!;
      await expectLater(
        repo.recordUnappliedReceipt(
          client,
          amountMinor: 4000001,
          currency: 'KES',
          on: CalendarDate(2026, 11, 20),
          at: at,
          transactionId: t,
        ),
        throwsA(isA<AllocationExceedsTransaction>()),
      );
      await repo.recordUnappliedReceipt(
        client,
        amountMinor: 4000000,
        currency: 'KES',
        on: CalendarDate(2026, 11, 20),
        at: at,
        transactionId: t,
      );
      await journal.sync();
      await noResidue();
      expect(await raw(BookAccount.money(bank), 'KES'), 10000000);
      expect(await raw(credit, 'KES'), -4000000);
      expect(await raw(fees, 'KES'), -6000000);
      expect(
        await raw(BookAccount.category(salesCategory, income: true), 'KES'),
        0,
      );
    });

    test('a third currency at its confirmed rate', () async {
      final id = await invoice();
      // USD 1,020.00 for the EUR 1,000.00; the consultant confirms
      // USD→KES 145.00 → KES 147,900.00; FX gain KES 560.00.
      await repo.allocate(
        id,
        on: CalendarDate(2026, 11, 20),
        at: at,
        amountMinor: 100000,
        receivedMinor: 102000,
        receivedCurrency: 'USD',
        receivedToBase: RateChoice(
          from: 'USD',
          to: 'KES',
          rateMicros: 145000000,
          source: RateSource.manual,
          effectiveFrom: CalendarDate(2026, 11, 20),
        ),
      );
      final books = await repo.booksOf(id);
      expect(books.gaps, isEmpty);
      for (final p in books.postings) {
        expect(p.functionalTotal, 0, reason: p.source);
      }
      expect(books.balance(ConsultingBook.owedToYou, 'EUR'), (0, 0));
      expect(books.balance(ConsultingBook.paymentsToMatch, 'USD'), (
        102000,
        14790000,
      ));
      expect(books.balance(ConsultingBook.realisedFxGain, 'KES'), (
        -56000,
        -56000,
      ));
      for (final c in ['EUR', 'USD']) {
        expect(books.balance(ConsultingBook.moneyInTransit, c), (0, 0));
      }
      await journal.sync();
      expect(await journal.unbalanced(), isEmpty);
      expect(await raw(BookAccount.owedToYou, 'EUR'), 0);
      expect(await raw(gain, 'KES'), -56000);
      expect(await raw(transit, 'USD'), 0);
      expect(await raw(transit, 'EUR'), 0);
    });
  });

  test('a Personal space gets no consulting postings', () async {
    await setUpSpace(SpaceKind.personal);
    final id = await invoice();
    final t = await moneyIn(15000000, 20);
    await repo.recordPayment(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 100000,
      transactionId: t,
      receivedMinor: 15000000,
      receivedCurrency: 'KES',
    );
    await journal.sync();
    final kinds = {
      for (final e in await db.select(db.journalEntries).get()) e.sourceKind,
    };
    expect(kinds, isNot(contains(JournalSource.consulting)));
    expect(await raw(BookAccount.owedToYou, 'EUR'), 0);
    expect(await raw(fees, 'EUR'), 0);
    expect(await raw(BookAccount.money(bank), 'KES'), 15000000);
  });
}
