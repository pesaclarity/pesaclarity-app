import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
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
      requestId: 'inv-$currency',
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
}
