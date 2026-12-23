import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../core/money/exchange_rates.dart';
import '../../core/money/money.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import 'app_settings_repository.dart';
import 'rate_history_repository.dart';

/// Where a space's settings keep the person's currency choices: the base
/// they count in, a second currency and their own rates.
const currencySettingsKey = 'currency.settings';

/// Where a space's settings keep the latest fetched rates.
const currencyRatesKey = 'currency.rates';

/// The base currency the saved currency settings [json] name (null before
/// any are saved). Amounts saved before a currency was chosen are in KES,
/// so that stays the base until the person picks one.
String savedBaseCurrency(Map<String, Object?>? json) {
  final base = json?['base'];
  return base is String && isKnownCurrency(base) ? base : BaseCurrency.code;
}

/// The rates the person set in the saved currency settings [json]: one
/// base unit buys that much of a currency.
Map<String, double> savedOwnRates(Map<String, Object?>? json) {
  final own = json?['ownRates'];
  return {
    if (own is Map)
      for (final MapEntry(:key, :value) in own.entries)
        if (key is String && value is num && value > 0) key: value.toDouble(),
  };
}

/// The converter [db]'s saved settings and kept rates make, read straight
/// from the space's database, so work that runs without the app's
/// providers (pairing own transfers, posting the journal, a repair)
/// converts as the app does. Read again only when [storedRatesSignature]
/// changes. Changes nothing.
Future<CurrencyConverter> storedCurrencyConverter(AppDatabase db) async {
  final signature = await storedRatesSignature(db);
  final cached = _stored[db];
  if (cached != null && cached.$1 == signature) return cached.$2;
  final converter = await _readStoredConverter(db);
  _stored[db] = (signature, converter);
  return converter;
}

final _stored = Expando<(String, CurrencyConverter)>();

/// What changes when [storedCurrencyConverter] would convert differently:
/// every day's kept rates, row by row, the saved settings (base currency
/// and the person's own rates), and the latest rates while no day's are
/// kept. A hash of the rows themselves, not only how many days there are:
/// a day's rates written again (from a backup, another member or a repair)
/// changes it, so the journal posts its exchanges again.
Future<String> storedRatesSignature(AppDatabase db) async {
  final rows = await db
      .customSelect(
        'SELECT day, rates FROM rate_snapshots ORDER BY day, rowid',
        readsFrom: {db.rateSnapshots},
      )
      .get();
  final kept = StringBuffer();
  for (final row in rows) {
    kept
      ..write(row.read<String>('day'))
      ..write('\u0000')
      ..write(row.read<String>('rates'))
      ..write('\u0000');
  }
  Future<String> setting(String key) async =>
      (await (db.select(
        db.appSettings,
      )..where((s) => s.key.equals(key))).getSingleOrNull())?.value ??
      '';
  final saved = await setting(currencySettingsKey);
  return '${rows.length}|'
      '${sha256.convert(utf8.encode(kept.toString()))}|'
      // With nothing saved, the base is the app's default.
      '${saved.isEmpty ? BaseCurrency.code : saved}|'
      '${rows.isEmpty ? await setting(currencyRatesKey) : ''}';
}

Future<CurrencyConverter> _readStoredConverter(AppDatabase db) async {
  final settings = DriftAppSettingsRepository(db);
  final saved = await settings.readJson(currencyRatesKey);
  final rates = saved == null ? null : ExchangeRates.fromSaved(saved);
  var history = await DriftRateHistoryRepository(db).read();
  // Rates fetched before rates were kept by day count as their day's.
  if (history.isEmpty && rates != null) {
    history = RateHistory([
      DayRates(CalendarDate.local(rates.fetchedAt), rates),
    ]);
  }
  final json = await settings.readJson(currencySettingsKey);
  return CurrencyConverter(
    base: savedBaseCurrency(json),
    rates: rates,
    ownRates: savedOwnRates(json),
    history: history,
  );
}
