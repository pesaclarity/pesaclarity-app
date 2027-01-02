import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/exchange_rates.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';
import 'rate_store.dart';

/// Exchange rates kept day by day, so a transaction converts at the rates of
/// its day rather than today's.
abstract interface class RateHistoryRepository {
  Future<RateHistory> read();

  /// Keeps [rates] as [day]'s, unless that day already has rates: the first
  /// rates of a day stay, so amounts from that day keep their value.
  Future<void> keep(CalendarDate day, ExchangeRates rates);

  /// The latest rates fetched, or null before any were.
  Future<ExchangeRates?> latest();

  /// Keeps [rates] as the latest fetched (the store only: the caller still
  /// writes the `currency.rates` setting for one release).
  Future<void> keepLatest(ExchangeRates rates);

  /// The rates the person set: one [base] unit buys that much of a
  /// currency. Rates kept against another base are left out.
  Future<Map<String, double>> own({String? base});

  /// Makes [rates] the person's own rates against [base], set [at] (the
  /// store only: the caller still writes `currency.settings`).
  Future<void> setOwn(String base, Map<String, double> rates, DateTime at);

  /// Runs [work] in one transaction of the database the rates are kept in,
  /// so a setting written beside them in the same database is kept with
  /// them or not at all.
  Future<T> atomically<T>(Future<T> Function() work);
}

class DriftRateHistoryRepository implements RateHistoryRepository {
  DriftRateHistoryRepository(this._db);

  final AppDatabase _db;

  /// From the exact, dated rate store (version 102, DB-42).
  @override
  Future<RateHistory> read() => RateStore.days(_db);

  /// Into the rate store alone (version 116).
  @override
  Future<void> keep(CalendarDate day, ExchangeRates rates) =>
      RateStore.keepDay(_db, day, rates);

  @override
  Future<ExchangeRates?> latest() => RateStore.latest(_db);

  @override
  Future<void> keepLatest(ExchangeRates rates) =>
      RateStore.copyLatest(_db, rates);

  @override
  Future<Map<String, double>> own({String? base}) =>
      RateStore.own(_db, base: base);

  @override
  Future<void> setOwn(String base, Map<String, double> rates, DateTime at) =>
      RateStore.setOwn(_db, base, rates, setAt: at);

  @override
  Future<T> atomically<T>(Future<T> Function() work) => _db.transaction(work);
}

/// Rates kept with the open space, as its currency settings are.
final rateHistoryRepositoryProvider = Provider<RateHistoryRepository>(
  (ref) => DriftRateHistoryRepository(ref.watch(appDatabaseProvider)),
);
