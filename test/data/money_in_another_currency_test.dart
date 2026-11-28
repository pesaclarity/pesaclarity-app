// Money in another currency than its account's, or than the one the person
// counts in: a card payment in dollars on a shilling account, the statement
// that lists it in shillings, and accounts held in another currency than
// the base. Each account shows and checks what its messages state, in its
// own currency; spending and income count each payment at the rates of its
// day (decision 0014); and the books balance, read in the base too.
//
// Synthetic data only: made-up names, numbers, messages and rates.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/core/money/money.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/accounts_repository.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/data/repositories/rate_history_repository.dart';
import 'package:pesaclarity/src/data/repositories/review_inbox_repository.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/features/accounts/domain/institution.dart';
import 'package:pesaclarity/src/features/balances/application/balances_providers.dart';
import 'package:pesaclarity/src/features/currency/application/currency_controller.dart';
import 'package:pesaclarity/src/features/sms/application/sms_ingestor.dart';
import 'package:ujumbe/ujumbe.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

int usd(int dollars, [int cents = 0]) => dollars * 100 + cents;

void main() {
  late AppDatabase db;

  setUp(() {
    db = openTestDatabase();
    addTearDown(() => BaseCurrency.code = 'KES');
  });

  Future<void> keepRate(int month, int day, double usdInShillings) =>
      DriftRateHistoryRepository(db).keep(
        CalendarDate(2026, month, day),
        ExchangeRates(
          base: 'KES',
          rates: {'KES': 1, 'USD': 1 / usdInShillings},
          fetchedAt: eat(2026, month, day, 7),
        ),
      );

  Future<void> countIn(String base) => DriftAppSettingsRepository(
    db,
  ).writeJson(CurrencyController.settingsKey, {'base': base, 'chosen': true});

  /// The Balances screen's accounts at [now].
  Future<BalancesOverview> balancesAt(DateTime now) async {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    await c.read(currencyControllerProvider.future);
    return c.read(balancesOverviewProvider.future);
  }

  /// [messages] read one by one from [sender], as they arrive on a phone.
  Future<void> receive(
    String sender,
    String institution,
    List<(String, DateTime)> messages,
  ) async {
    final converter = await CurrencyController.storedConverter(db);
    final ingestor = SmsIngestor(
      accounts: DriftAccountsRepository(db, converter: converter),
      transactions: DriftTransactionsRepository(db, converter: converter),
      reviewInbox: DriftReviewInboxRepository(db),
      parse: (packs, messages) async => parseAll(packs, messages),
    );
    final packs = [
      institutionCatalogue.singleWhere((i) => i.id == institution),
    ];
    for (final (body, at) in messages) {
      await ingestor.ingest([
        SmsMessage(sender: sender, body: body, receivedAt: at),
      ], packs);
    }
  }

  /// What `[from, to)` counted, by the journal, in [base].
  Future<LedgerTotals> totals(
    DateTime from,
    DateTime to, {
    String base = 'KES',
  }) async {
    final converter = await CurrencyController.storedConverter(db);
    return LedgerTotals.of(
      await DriftTransactionsRepository(
        db,
        converter: converter,
      ).ledgerEntries(from: DateTime.utc(1970), to: DateTime.utc(9999)),
      from: from,
      to: to,
      currency: base,
      journal: await JournalRepository(db).read(converter: converter),
    );
  }

  /// Every stored entry sums to zero in each currency, and every entry read
  /// in the base, what it holds in another currency included, sums to zero
  /// there: debits equal credits.
  Future<void> expectBooksBalance() async {
    final journal = JournalRepository(db);
    expect(await journal.unbalanced(), isEmpty);
    final converter = await CurrencyController.storedConverter(db);
    for (final live in [false, true]) {
      final books = Books.of(
        const [],
        accounts: await DriftAccountsRepository(
          db,
          converter: converter,
        ).openings(),
        categories: const {},
        journal: await journal.entries(converter: converter, live: live),
      );
      expect(books.unbalanced, isEmpty);
      expect(
        books
            .trialBalance(currency: converter.base)
            .values
            .fold(0, (sum, v) => sum + v),
        0,
      );
    }
  }

  Future<int> account(String name, String currency, int opening) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          name: name,
          type: AccountType.bank,
          currency: Value(currency),
          openingBalanceMinor: Value(opening),
          openingDate: eat(2026, 11, 1, 0),
          institutionId: const Value('kcb'),
        ),
      );

  var n = 0;
  TransactionsCompanion tx(
    int accountId,
    DateTime at,
    int amount, {
    String currency = 'KES',
    bool inflow = false,
    int? balance,
    String? receipt,
    TransactionSource source = TransactionSource.sms,
  }) => TransactionsCompanion.insert(
    accountId: accountId,
    occurredAt: at,
    amountMinor: amount,
    currency: Value(currency),
    direction: inflow
        ? TransactionDirection.inflow
        : TransactionDirection.outflow,
    kind: const Value(TransactionKind.bank),
    source: source,
    receiptNo: Value(receipt),
    messageHash: Value('message-${n++}'),
    dedupeKey: Value('key-${n++}'),
    balanceAfterMinor: Value(balance),
  );

  group('a card payment in dollars on a shilling account', () {
    test("comes off once: the balance is the next message's, and it "
        'matches', () async {
      // KCB says KES 20,000.00 is available; USD 10.00 goes on the card and
      // KCB takes KES 1,290.00 for it; after KES 200 more, KCB says KES
      // 18,510.00 is left.
      await keepRate(10, 20, 129);
      await receive('KCB', 'kcb', [
        (
          'Dear JANE DOE, your KCB A/C 123***890 has been credited with KES '
              '5,000.00 from EXAMPLE EMPLOYER on 20/10/2026 at 9:00 AM. Ref: '
              'FT0000000001. Avail Bal KES 20,000.00',
          DateTime.utc(2026, 10, 20, 6, 0, 30),
        ),
        (
          'USD 10.00 transaction made on KCB card 4111***0007 at '
              'example-store.co on 22/10/2026 21:05pm, Avail balance KES '
              '18,710.00 Enquiries call +254700000000.',
          DateTime.utc(2026, 10, 22, 18, 6),
        ),
        (
          'Dear Customer, your acc 1234567890 has been debited KES 1,290.00 '
              'Card Purchase at KCB DATA PROCESSING CENTRE at 21:06:10 on 22 '
              'OCT 2026. For any queries call KCB on  +254700000000',
          DateTime.utc(2026, 10, 22, 18, 7),
        ),
        (
          'Dear JANE DOE, your KCB A/C 123***890 has been debited with KES '
              '200.00 to EXAMPLE SHOP on 23/10/2026 at 10:00 AM. Ref: '
              'FT0000000002. Avail Bal KES 18,510.00',
          DateTime.utc(2026, 10, 23, 7, 0, 30),
        ),
      ]);
      // The card payment and KCB's debit for it are one transaction, in
      // dollars, with the rate KCB took.
      final rows = await db.select(db.transactions).get();
      expect(rows, hasLength(3));
      final card = rows.singleWhere((r) => r.currency == 'USD');
      expect((card.amountMinor, card.fxRateCurrency), (usd(10), 'KES'));

      final kcb = (await balancesAt(eat(2026, 10, 24))).accounts.single;
      expect(kcb.heldMinor, kes(18510));
      expect(kcb.check.status, BalanceStatus.matches);
      expect(kcb.check.gaps, isEmpty);

      // October's spending counts it once, at what KCB took. The rate is
      // kept in millionths (one shilling bought USD 0.007752), which gives
      // back KES 1,289.99.
      final october = await totals(eat(2026, 10, 1, 0), eat(2026, 11, 1, 0));
      expect(october.spendingMinor, kes(1290 + 200) - 1);

      // The journal: spending in dollars, and KCB moved in shillings
      // against Currency exchange, so nothing in dollars is left on KCB.
      // The cent that rounding leaves is a gap within a unit, which the
      // check counts as matching.
      final journal = JournalRepository(db);
      final stored = await journal.balances();
      expect(stored[(BookAccount.money(card.accountId), 'USD')] ?? 0, 0);
      expect(stored[(BookAccount.money(card.accountId), 'KES')], kes(18510));
      expect(stored[(BookAccount.currencyExchange, 'USD')], -usd(10));
      expect(stored[(BookAccount.currencyExchange, 'KES')], kes(1290) - 1);
      expect(await journal.openGaps(), {card.accountId: -1});
      await expectBooksBalance();
    });

    test("with only its own message, at the day's rate", () async {
      await keepRate(11, 10, 130);
      final converter = await CurrencyController.storedConverter(db);
      final transactions = DriftTransactionsRepository(
        db,
        converter: converter,
      );
      final kcb = await account('KCB', 'KES', kes(20000));
      await transactions.addNew([
        tx(kcb, eat(2026, 11, 9), kes(500), inflow: true, balance: kes(20000)),
      ]);
      await transactions.addNew([
        tx(kcb, eat(2026, 11, 10, 9), usd(10), currency: 'USD'),
      ]);
      // 20,000 less USD 10.00 at 130 (1,300) less 200.
      await transactions.addNew([
        tx(kcb, eat(2026, 11, 11), kes(200), balance: kes(18500)),
      ]);

      final shown = (await balancesAt(eat(2026, 11, 12))).accounts.single;
      expect(shown.heldMinor, kes(18500));
      expect(shown.check.status, BalanceStatus.matches);
      expect(await JournalRepository(db).openGaps(), isEmpty);
      final november = await totals(eat(2026, 11, 1, 0), eat(2026, 12, 1, 0));
      expect(november.spendingMinor, kes(1300 + 200));
      await expectBooksBalance();
    });
  });

  group('an account in another currency than the one the person counts '
      'in', () {
    test('counting in USD, an M-Pesa that is empty holds nothing, with no '
        'gap', () async {
      // KES 130,000 in on 10 Nov (USD 1 = KES 130), all of it out on 20 Nov
      // (USD 1 = KES 140).
      await countIn('USD');
      await keepRate(11, 10, 130);
      await keepRate(11, 20, 140);
      await receive('MPESA', 'mpesa', [
        (
          'TKA0000101 Confirmed.You have received Ksh130,000.00 from JOHN '
              'KAMAU 0700***002 on 10/11/26 at 9:00 AM  New M-PESA balance is '
              'Ksh130,000.00.',
          DateTime.utc(2026, 11, 10, 6, 0, 4),
        ),
        (
          'TKA0000102 Confirmed. Ksh130,000.00 paid to EXAMPLE MOTORS. on '
              '20/11/26 at 1:40 PM.New M-PESA balance is Ksh0.00. Transaction '
              'cost, Ksh0.00. Amount you can transact within the day is '
              '369,500.00.',
          DateTime.utc(2026, 11, 20, 10, 40, 5),
        ),
      ]);

      final overview = await balancesAt(eat(2026, 11, 21));
      final mpesa = overview.accounts.single;
      expect((mpesa.heldMinor, mpesa.opening.currency), (0, 'KES'));
      expect(mpesa.check.status, BalanceStatus.matches);
      expect(mpesa.check.gaps, isEmpty);
      expect(mpesa.inBaseMinor, 0);
      expect(overview.totalMinor('USD'), 0);

      // Each at the rates of its day: the payment is USD 928.57 of
      // spending, and the money in from someone not named yet waits in Not
      // yet sorted as USD 1,000.00.
      final november = await totals(
        eat(2026, 11, 1, 0),
        eat(2026, 12, 1, 0),
        base: 'USD',
      );
      expect(november.spendingMinor, usd(928, 57));
      final converter = await CurrencyController.storedConverter(db);
      final inBase = await JournalRepository(db).read(converter: converter);
      expect(
        inBase.balanceOf(BookAccount.notYetSorted, currency: 'USD'),
        usd(1000),
      );
      // The shillings lost USD 71.43 in dollars while M-Pesa held them: a
      // move in value, in Currency exchange, not money on M-Pesa.
      expect(
        inBase.balanceOf(BookAccount.currencyExchange, currency: 'USD'),
        usd(71, 43),
      );
      await expectBooksBalance();
    });

    test(
      'counting in KES, a dollar account shows and checks its dollars',
      () async {
        // USD 1,000 in on 10 Nov (USD 1 = KES 130), USD 10 out on 20 Nov
        // (USD 1 = KES 140); KCB says USD 990.00.
        await keepRate(11, 10, 130);
        await keepRate(11, 20, 140);
        await receive('KCB', 'kcb', [
          (
            'Dear Customer, USD 1,000.00 has been credited to your account '
                '****0002 on 10/11/2026 at 10:15. Transaction Ref: '
                'KCB0000000008. Your available balance is USD 1,000.00.',
            DateTime.utc(2026, 11, 10, 7, 15, 30),
          ),
          (
            'Dear Customer, USD 10.00 has been debited from your account '
                '****0002 on 20/11/2026 at 10:15. Transaction Ref: '
                'KCB0000000009. Your available balance is USD 990.00.',
            DateTime.utc(2026, 11, 20, 7, 15, 30),
          ),
        ]);

        final overview = await balancesAt(eat(2026, 11, 21));
        final dollars = overview.accounts.single;
        expect(dollars.account.currency, 'USD');
        expect(
          (dollars.heldMinor, dollars.opening.currency),
          (usd(990), 'USD'),
        );
        expect(dollars.check.status, BalanceStatus.matches);
        expect(dollars.check.gaps, isEmpty);
        // In shillings, the dollars it holds at the rate they came in at.
        expect(dollars.inBaseMinor, kes(990 * 130));
        expect(overview.totalMinor('KES'), kes(990 * 130));

        // The USD 10.00 out is spending at its day's rate.
        final november = await totals(eat(2026, 11, 1, 0), eat(2026, 12, 1, 0));
        expect(november.spendingMinor, kes(1400));
        await expectBooksBalance();
      },
    );
  });

  group('data already on phones', () {
    test('a card payment the journal took off twice comes off once after '
        'the update', () async {
      final kcb = await account('KCB', 'KES', kes(20000));
      final transactions = DriftTransactionsRepository(db);
      await transactions.addNew([
        tx(kcb, eat(2026, 11, 9), kes(500), inflow: true, balance: kes(20000)),
        tx(kcb, eat(2026, 11, 10, 9), usd(10), currency: 'USD'),
        tx(kcb, eat(2026, 11, 11), kes(200), balance: kes(18500)),
      ]);
      // The journal as earlier versions posted it, which never read a
      // payment in another currency in its account's: the dollars on KCB,
      // and the shillings they took as a gap in Not yet sorted.
      final before = JournalRepository(db);
      await before.sync();
      await keepRate(11, 10, 130);
      final settings = DriftAppSettingsRepository(db);
      await settings.writeJson('journal.exchangeRates', {
        'signature': await CurrencyController.storedRatesSignature(db),
      });
      expect(await db.select(db.journalDirty).get(), isEmpty);
      final old = await before.balances();
      expect(old[(BookAccount.money(kcb), 'USD')], -usd(10));
      expect(old[(BookAccount.money(kcb), 'KES')], kes(18500));

      // The update reposts KCB once, from the same records.
      final journal = JournalRepository(db);
      final converter = await CurrencyController.storedConverter(db);
      final inBase = await journal.read(converter: converter);
      final opening = (await DriftAccountsRepository(
        db,
        converter: converter,
      ).openings()).single;
      expect(inBase.heldAt(opening, at: eat(2026, 12, 1, 0)), kes(18500));
      expect(await journal.openGaps(), isEmpty);
      final stored = await journal.balances();
      expect(stored[(BookAccount.money(kcb), 'USD')] ?? 0, 0);
      // What was posted before is reversed, never edited.
      final reversals = await (db.select(
        db.journalEntries,
      )..where((j) => j.reverses.isNotNull())).get();
      expect(reversals, isNotEmpty);
      expect((await journal.sync()).changed, isFalse);
      await expectBooksBalance();
    });

    test('a dollar account needs nothing stored put right', () async {
      await keepRate(11, 10, 130);
      await keepRate(11, 20, 140);
      final dollars = await account('KCB USD', 'USD', 0);
      await DriftTransactionsRepository(db).addNew([
        tx(
          dollars,
          eat(2026, 11, 10),
          usd(1000),
          currency: 'USD',
          inflow: true,
          balance: usd(1000),
        ),
        tx(
          dollars,
          eat(2026, 11, 20),
          usd(10),
          currency: 'USD',
          balance: 99000,
        ),
      ]);
      final journal = JournalRepository(db);
      await journal.sync();
      // The stored journal is what the new rules post: it is only read
      // differently.
      expect((await journal.rebuild()).changed, isFalse);
      final shown = (await balancesAt(eat(2026, 11, 21))).accounts.single;
      expect((shown.heldMinor, shown.opening.currency), (usd(990), 'USD'));
      expect(shown.check.gaps, isEmpty);
    });
  });
}
