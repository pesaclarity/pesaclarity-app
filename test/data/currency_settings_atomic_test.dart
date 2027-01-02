// Saving the currency settings writes the settings and the own rates in
// one transaction: when the own rates cannot be kept, the settings are as
// they were. Own rates the upgrade left in the settings stay there.
// Synthetic data.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/core/money/money.dart';
import 'package:pesaclarity/src/core/time/clock.dart';
import 'package:pesaclarity/src/data/currency/currency_service.dart';
import 'package:pesaclarity/src/data/database/app_database.dart';
import 'package:pesaclarity/src/data/database/database_providers.dart';
import 'package:pesaclarity/src/data/repositories/app_settings_repository.dart';
import 'package:pesaclarity/src/data/repositories/rate_history_repository.dart';
import 'package:pesaclarity/src/data/repositories/rate_store.dart';
import 'package:pesaclarity/src/data/repositories/stored_currency.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../helpers/test_app.dart';

void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 12, 1, 9);

  setUp(() {
    db = openTestDatabase();
    addTearDown(() => BaseCurrency.code = 'KES');
  });

  ProviderContainer container({RateHistoryRepository? history}) {
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        if (history != null)
          rateHistoryRepositoryProvider.overrideWithValue(history),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  Future<Map<String, Object?>?> saved() =>
      DriftAppSettingsRepository(db).readJson(currencySettingsKey);

  test('when the own rates cannot be kept, the settings are not saved '
      'either', () async {
    await DriftAppSettingsRepository(db)
        .writeJson(currencySettingsKey, {'base': 'USD', 'chosen': true});
    await RateStore.setOwn(db, 'USD', {'KES': 130.0});

    final c = container(history: _FailingOwn(DriftRateHistoryRepository(db)));
    await c.read(currencyServiceProvider.future);
    await expectLater(
      c.read(currencyServiceProvider.notifier).setSecondary('KES'),
      throwsStateError,
    );

    expect(await saved(), {'base': 'USD', 'chosen': true});
    expect(await RateStore.own(db), {'KES': 130.0});
  });

  test('a save keeps the settings and own rates together', () async {
    final c = container();
    await c.read(currencyServiceProvider.notifier).choose('USD');
    await c.read(currencyServiceProvider.notifier).setOwnRate('KES', 130);

    expect(await saved(), {'base': 'USD', 'chosen': true});
    final rows = await db.select(db.ownRates).get();
    expect([for (final r in rows) (r.currency, r.base)], [('KES', 'USD')]);
  });

  test('own rates the upgrade left in the settings stay through a save, '
      'unread', () async {
    await DriftAppSettingsRepository(db).writeJson(currencySettingsKey, {
      'base': 'USD',
      'chosen': true,
      'ownRates': {'KES': 125.0},
    });
    await RateStore.setOwn(db, 'EUR', {'KES': 130.0});

    final c = container();
    final before = await c.read(currencyServiceProvider.future);
    // Kept against another base: not read as the person's rate in USD.
    expect(before.ownRates, isEmpty);
    await c.read(currencyServiceProvider.notifier).setSecondary('KES');

    expect(await saved(), {
      'base': 'USD',
      'chosen': true,
      'secondary': 'KES',
      'ownRates': {'KES': 125.0},
    });
  });
}

/// The rate store, with own rates that cannot be kept.
class _FailingOwn implements RateHistoryRepository {
  _FailingOwn(this._inner);

  final RateHistoryRepository _inner;

  @override
  Future<void> setOwn(String base, Map<String, double> rates, DateTime at) =>
      throw StateError('own rates could not be kept');

  @override
  Future<T> atomically<T>(Future<T> Function() work) => _inner.atomically(work);

  @override
  Future<RateHistory> read() => _inner.read();

  @override
  Future<void> keep(CalendarDate day, ExchangeRates rates) =>
      _inner.keep(day, rates);

  @override
  Future<ExchangeRates?> latest() => _inner.latest();

  @override
  Future<void> keepLatest(ExchangeRates rates) => _inner.keepLatest(rates);

  @override
  Future<Map<String, double>> own({String? base}) => _inner.own(base: base);
}
