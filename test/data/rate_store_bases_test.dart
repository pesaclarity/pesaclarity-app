// The rate store never reads a rate against a base it was not kept
// against. Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/rate_store.dart';
import 'package:pesaclarity/src/data/repositories/stored_currency.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

final _dec1 = CalendarDate(2026, 12, 1);
final _at = DateTime.utc(2026, 12, 1, 6);

ExchangeRates _rates(Map<String, double> rates, {String base = 'USD'}) =>
    ExchangeRates(base: base, rates: {...rates, base: 1.0}, fetchedAt: _at);

void main() {
  late AppDatabase db;

  setUp(() => db = openTestDatabase());

  Future<void> ownRow(String currency, String base, int n, int d) => db
      .into(db.ownRates)
      .insert(
        OwnRatesCompanion.insert(
          currency: currency,
          base: base,
          rateNumerator: n,
          rateDenominator: d,
        ),
      );

  test('own rates are read against one base only', () async {
    await ownRow('KES', 'USD', 130, 1);
    await ownRow('UGX', 'USD', 3700, 1);
    await ownRow('GBP', 'EUR', 86, 100);

    expect(await RateStore.own(db, base: 'USD'), {'KES': 130.0, 'UGX': 3700.0});
    expect(await RateStore.own(db, base: 'EUR'), {'GBP': 0.86});
    expect(await RateStore.own(db, base: 'KES'), isEmpty);
    // With no base, the one most rows share.
    expect(await RateStore.own(db), {'KES': 130.0, 'UGX': 3700.0});
  });

  test(
    'the converter leaves out own rates kept against another base',
    () async {
      await DriftAppSettingsRepository(db)
          .writeJson(currencySettingsKey, {'base': 'KES', 'chosen': true});
      await ownRow('UGX', 'USD', 3700, 1);

      final converter = await storedCurrencyConverter(db);
      expect(converter.base, 'KES');
      expect(converter.ownRates, isEmpty);
    },
  );

  test('a day with a row against another base reads the first base kept '
      'alone', () async {
    await RateStore.copyDay(db, _dec1, _rates({'KES': 129.2}));
    await db
        .into(db.datedRates)
        .insert(
          DatedRatesCompanion.insert(
            kind: 'day',
            day: _dec1.toString(),
            base: 'EUR',
            currency: 'GBP',
            rateNumerator: 86,
            rateDenominator: 100,
            fetchedAt: _at,
          ),
        );

    final day = (await RateStore.days(db)).on(_dec1)!.rates;
    expect(day.base, 'USD');
    expect(day.rates, {'KES': 129.2, 'USD': 1.0});
  });
}
