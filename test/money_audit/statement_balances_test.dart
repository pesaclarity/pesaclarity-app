import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/consulting_billing_repository.dart';
import 'package:pesaclarity/src/data/repositories/journal_repository.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/business_report.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/spaces/space.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

// Release gate §2: the statements themselves, not only balanced journals.
// A consulting business in KES: EUR 1,000 invoiced on 31 October at
// 147.34 (KES 147,340.00); KES 150,000.00 received for it on 20 November
// in the bank, linked and filed as income; KES 2,500.00 of spending on 25
// November. Asserted: profit and loss, the balance sheet, receivables and
// cash, as at the end of October and of November. Synthetic data only.
void main() {
  late AppDatabase db;
  late ConsultingBillingRepository repo;
  late JournalRepository journal;
  late int bank;
  late Map<int, String> names;
  final at = DateTime.utc(2026, 11, 1, 9);
  const converter = CurrencyConverter(base: 'KES', ownRates: {'EUR': 0.1});

  final october = ReportPeriod(
    CalendarDate(2026, 10, 1),
    CalendarDate(2026, 11, 1),
    'October',
  );
  final november = ReportPeriod(
    CalendarDate(2026, 11, 1),
    CalendarDate(2026, 12, 1),
    'November',
  );

  setUp(() async {
    db = openTestDatabase();
    await db.becomeSpace(SpaceKind.business);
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
    final categories = await db.select(db.categories).get();
    names = {for (final c in categories) c.id: c.name};
    final income = categories.firstWhere((c) => c.type == CategoryType.income);
    final spend = categories.firstWhere((c) => c.type == CategoryType.expense);

    final client = await repo.addClient(
      name: 'Northwind Sample',
      defaultCurrency: 'EUR',
      at: at,
    );
    await repo.addDayRate(
      clientId: client,
      amountMinor: 100000,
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
    final id = await repo.draftForPeriod(
      clientId: client,
      from: CalendarDate(2026, 10, 1),
      to: CalendarDate(2026, 10, 31),
      requestId: 'oct',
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
    Future<int> tx(int minor, TransactionDirection d, int day, int cat) => db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            accountId: bank,
            occurredAt: DateTime.utc(2026, 11, day, 8),
            amountMinor: minor,
            direction: d,
            source: TransactionSource.manual,
            categoryOverrideId: Value(cat),
          ),
        );
    final got = await tx(15000000, TransactionDirection.inflow, 20, income.id);
    await repo.recordPayment(
      id,
      on: CalendarDate(2026, 11, 20),
      at: at,
      paidMinor: 100000,
      transactionId: got,
      receivedMinor: 15000000,
      receivedCurrency: 'KES',
    );
    await tx(250000, TransactionDirection.outflow, 25, spend.id);
  });
  tearDown(() => db.close());

  Future<Books> books() async => Books.of(
    const [],
    accounts: const [],
    categories: const {},
    journal: await journal.entries(converter: converter, live: true),
  );

  test(
    'profit and loss: fees in October; FX gain and spending in November',
    () async {
      final b = await books();
      final oct = profitAndLoss(
        b,
        october,
        categoryNames: names,
        currency: 'KES',
      );
      expect(oct.incomeMinor, 14734000, reason: 'EUR 1,000 at 147.34');
      expect(oct.costsMinor, 0);
      final nov = profitAndLoss(
        b,
        november,
        categoryNames: names,
        currency: 'KES',
      );
      // The receipt is not income again: only the realised gain of
      // KES 2,660.00 (150,000.00 less 147,340.00).
      expect(nov.incomeMinor, 266000);
      expect(nov.costsMinor, 250000);
      expect(
        b.profit(
          currency: 'KES',
          from: DateTime.utc(2026, 10),
          to: DateTime.utc(2026, 12),
        ),
        14734000 + 266000 - 250000,
      );
    },
  );

  test('balance sheet, receivables and cash at each month end', () async {
    final b = await books();
    final endOct = balanceSummary(b, october, currency: 'KES');
    expect(endOct.owedToYouMinor, 14734000, reason: 'receivable at 147.34');
    expect(endOct.moneyMinor, 0, reason: 'no cash yet');
    final endNov = balanceSummary(b, november, currency: 'KES');
    expect(endNov.owedToYouMinor, 0);
    expect(endNov.moneyMinor, 15000000 - 250000);
    // Assets less liabilities equal the profit to date (no capital).
    final tb = b.trialBalance(currency: 'KES', to: DateTime.utc(2026, 12));
    var assets = 0;
    var liabilities = 0;
    for (final MapEntry(:key, :value) in tb.entries) {
      switch (key.accountClass) {
        case BookAccountClass.asset:
          assets += value;
        case BookAccountClass.liability:
          liabilities -= value;
        case _:
          break;
      }
    }
    expect(assets - liabilities, 14734000 + 266000 - 250000);
    // The exchange bridge leaves EUR +1,000.00 and KES -147,340.00 on
    // Currency exchange: worth nothing in KES, so no residue in a
    // statement.
    expect(tb[BookAccount.currencyExchange] ?? 0, 0);
    expect(tb[BookAccount.moneyInTransit] ?? 0, 0);
    expect(
      tb[const BookAccount.fixed(BookAccountKind.paymentsToMatch)] ?? 0,
      0,
    );
  });
}
