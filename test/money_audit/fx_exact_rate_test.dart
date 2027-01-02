// Phase 1, FX-1 (audit C7, doc 23): the rate a person got is kept exactly,
// as a ratio of the two amounts, beside its millionths. USD 1,000.00 that
// took KES 130,000.00 converts back to KES 130,000.00, not 130,005.20.
// Moved here from test_audit/c7_rate_micros_drift_test.dart, so it runs in
// CI. C7a now goes through the card twin merge as stored, C7b through a
// transfer side with the exact rate; both expect the values C7 expected.
// Synthetic account, references and amounts.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exact_rate.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/transactions_repository.dart';
import 'package:pesaclarity/src/domain/ledger/cross_currency_transfers.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

import '../domain/fixtures.dart';
import '../helpers/test_app.dart';

void main() {
  group('ExactRate', () {
    test('from two amounts, in lowest terms', () {
      // One KES bought 1/130 USD.
      final rate = ExactRate.fromAmounts(
        fromMinor: 13000000,
        fromCurrency: 'KES',
        toMinor: 100000,
        toCurrency: 'USD',
      )!;
      expect((rate.numerator, rate.denominator), (1, 130));
      expect(rate.micros, 7692);
      expect(rate.inverse.toString(), '130/1');
    });

    test('currencies with different decimals', () {
      // JPY has none: JPY 15,000 took KES 13,000.00.
      final rate = ExactRate.fromAmounts(
        fromMinor: 1300000,
        fromCurrency: 'KES',
        toMinor: 15000,
        toCurrency: 'JPY',
      )!;
      expect(rate, const ExactRate(150, 130));
      expect(
        convertMinorExact(15000, from: 'JPY', to: 'KES', rate: rate.inverse),
        1300000,
      );
    });

    test('rounds once, half away from zero', () {
      const half = ExactRate(1, 2);
      expect(convertMinorExact(5, from: 'KES', to: 'KES', rate: half), 3);
      expect(convertMinorExact(-5, from: 'KES', to: 'KES', rate: half), -3);
      expect(convertMinorExact(4, from: 'KES', to: 'KES', rate: half), 2);
      const third = ExactRate(1, 3);
      expect(convertMinorExact(5, from: 'KES', to: 'KES', rate: third), 2);
    });

    test('a ratio the millionths no longer agree with is not read', () {
      expect(
        ExactRate.kept(micros: 7692, numerator: 1, denominator: 130),
        const ExactRate(1, 130),
      );
      // A writer changed only the millionths: the old ratio is stale.
      expect(
        ExactRate.kept(micros: 7752, numerator: 1, denominator: 130),
        isNull,
      );
      expect(ExactRate.kept(micros: 7692), isNull);
    });
  });

  group('a USD card payment and its KES debit', () {
    // The day's rate is 129; the bank took 130.
    const converter = CurrencyConverter(
      base: 'KES',
      ownRates: {'USD': 1 / 129},
    );
    late AppDatabase db;
    late DriftTransactionsRepository repo;
    late int kcb;

    setUp(() async {
      db = openTestDatabase();
      repo = DriftTransactionsRepository(db, converter: converter);
      kcb = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'KCB',
              type: AccountType.bank,
              openingDate: eat(2026, 10, 1),
              institutionId: const Value('kcb'),
            ),
          );
    });
    tearDown(() => db.close());

    TransactionsCompanion sms(DateTime at, int amount, String currency) =>
        TransactionsCompanion.insert(
          accountId: kcb,
          occurredAt: at,
          amountMinor: amount,
          direction: TransactionDirection.outflow,
          kind: const Value(TransactionKind.bank),
          currency: Value(currency),
          source: TransactionSource.sms,
          messageHash: Value('h$amount'),
          readBy: const Value('0.3.0 kcb@0.3.1'),
          receiptNo: const Value('FT26354CARD9'),
        );

    test('C7a: USD 1,000.00 that took KES 130,000.00 moves the account by '
        'exactly KES 130,000.00', () async {
      await repo.addNew([sms(eat(2026, 11, 20, 9), 100000, 'USD')]);
      await repo.addNew([sms(eat(2026, 11, 20, 9, 5), 13000000, 'KES')]);

      final row = await db.select(db.transactions).getSingle();
      expect((row.amountMinor, row.currency), (100000, 'USD'));
      expect((row.fxRateNum, row.fxRateDen), (1, 130));
      expect(row.fxRateMicros, 7692, reason: 'still written for a release');
      expect(recordIn(row, 'KES', converter), 13000000);
      expect(convertRecord(row, converter)!.baseMinor, 13000000);

      final entries = await repo.ledgerEntries(
        from: eat(2026, 11, 1),
        to: eat(2026, 12, 1),
      );
      expect(entries.single.amountMinor, 13000000);
      expect(entries.single.gotRateExact, const ExactRate(1, 130));
    });

    test(
      'a rate typed the other way round is kept as its exact inverse',
      () async {
        await repo.addNew([sms(eat(2026, 11, 20, 9), 100000, 'USD')]);
        final row = await db.select(db.transactions).getSingle();
        // "1 USD = 130 KES", kept as one KES bought 1/130 USD.
        await repo.setRateGot(
          row.id,
          currency: 'KES',
          exact: ExactRate.of(130)!.inverse,
        );
        final rated = await db.select(db.transactions).getSingle();
        expect(recordIn(rated, 'KES', converter), 13000000);
        expect(rated.fxRateMicros, 7692);
      },
    );

    test(
      'changing only the millionths drops the exact rate from reads',
      () async {
        await repo.addNew([sms(eat(2026, 11, 20, 9), 100000, 'USD')]);
        await repo.addNew([sms(eat(2026, 11, 20, 9, 5), 13000000, 'KES')]);
        await db
            .update(db.transactions)
            .write(const TransactionsCompanion(fxRateMicros: Value(7752)));
        final row = await db.select(db.transactions).getSingle();
        expect(exactRateGot(row), isNull);
        // Read at the millionths, as before version 105.
        expect(recordIn(row, 'KES', converter), 12899897);
      },
    );

    test('a statement line gives the exact rate from the two amounts', () {
      final record = TransactionRecord(
        id: 1,
        accountId: kcb,
        occurredAt: eat(2026, 11, 20, 9),
        amountMinor: 100000,
        direction: TransactionDirection.outflow,
        feeMinor: 0,
        currency: 'USD',
        source: TransactionSource.sms,
        hiddenFromTotals: false,
      );
      final rate = rateGotFrom(record, 13000000, 'KES', atDayRates: 12900000);
      expect(rate, const ExactRate(1, 130));
    });
  });

  test('C7b: USD 100,000.00 changed into exactly KES 13,000,000.00 at a kept '
      'rate posts no exchange cost', () {
    final at = DateTime.utc(2026, 11, 20, 9);
    final out = LedgerEntry(
      id: 1,
      accountId: 1,
      occurredAt: at,
      amountMinor: 10000000, // USD 100,000.00
      direction: TransactionDirection.outflow,
      kind: TransactionKind.bank,
      currency: 'USD',
      gotRateMicros: 7692,
      gotRateExact: const ExactRate(1, 130),
      gotRateCurrency: 'KES',
    );
    final into = LedgerEntry(
      id: 2,
      accountId: 2,
      occurredAt: at,
      amountMinor: 1300000000, // KES 13,000,000.00
      direction: TransactionDirection.inflow,
      kind: TransactionKind.bank,
      currency: 'KES',
    );
    expect(arrivedInOutCurrency(out, into, (from, to, at) => null), 10000000);
  });
}
