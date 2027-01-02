import 'package:drift/drift.dart';

import '../../core/money/exact_rate.dart';
import '../../core/money/exchange_rates.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';

/// The exact, dated rate store (version 102, DB-42, C7): [DatedRates] and
/// [OwnRates], each rate an exact ratio ([ExactRate]). Every reader of
/// rates reads here. The settings and `rate_snapshots` they replace are
/// still written beside them for one release, so a file taken back to the
/// version before reads what it always read.
abstract final class RateStore {
  static const _day = 'day';
  static const _latest = 'latest';

  /// Every day's kept rates: the first fetched each local day.
  static Future<RateHistory> days(AppDatabase db) async {
    final rows =
        await (db.select(db.datedRates)
              ..where((r) => r.kind.equals(_day))
              ..orderBy([
                (r) => OrderingTerm.asc(r.day),
                (r) => OrderingTerm.asc(r.id),
              ]))
            .get();
    final byDay = <String, List<DatedRateRow>>{};
    for (final r in rows) {
      (byDay[r.day] ??= []).add(r);
    }
    return RateHistory([
      for (final MapEntry(key: day, value: set) in byDay.entries)
        if (_parseDay(day) case final d?) DayRates(d, _ratesOf(set)),
    ]);
  }

  /// The latest rates fetched, or null before any were.
  static Future<ExchangeRates?> latest(AppDatabase db) async {
    final newest =
        await (db.select(db.datedRates)
              ..where((r) => r.kind.equals(_latest))
              ..orderBy([
                (r) => OrderingTerm.desc(r.fetchedAt),
                (r) => OrderingTerm.desc(r.id),
              ])
              ..limit(1))
            .getSingleOrNull();
    if (newest == null) return null;
    final set = await (db.select(
      db.datedRates,
    )..where((r) => r.kind.equals(_latest) & r.day.equals(newest.day))).get();
    return _ratesOf(set);
  }

  static CalendarDate? _parseDay(String text) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
    if (match == null) return null;
    return CalendarDate(
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3]!),
    );
  }

  static ExchangeRates _ratesOf(List<DatedRateRow> set) => ExchangeRates(
    base: set.first.base,
    rates: {
      for (final r in set)
        r.currency: ExactRate(r.rateNumerator, r.rateDenominator).value,
    },
    fetchedAt: set.first.fetchedAt.toUtc(),
  );

  /// Keeps [rates] as [day]'s, unless that day already has rates: the
  /// first rates of a day stay, so amounts from that day keep their value.
  /// In [DatedRates] alone since version 116; `rate_snapshots` is no longer
  /// written.
  static Future<void> keepDay(
    AppDatabase db,
    CalendarDate day,
    ExchangeRates rates,
  ) => db.transaction(() => copyDay(db, day, rates));

  /// [rates] as [day]'s in [DatedRates] only, unless that day has rates.
  static Future<void> copyDay(
    AppDatabase db,
    CalendarDate day,
    ExchangeRates rates,
  ) async {
    final kept =
        await (db.selectOnly(db.datedRates)
              ..addColumns([db.datedRates.id])
              ..where(
                db.datedRates.kind.equals(_day) &
                    db.datedRates.day.equals(day.toString()),
              )
              ..limit(1))
            .getSingleOrNull();
    if (kept != null) return;
    await _insert(db, _day, day, rates);
  }

  /// Keeps [rates] as the latest fetched, in place of any fetched earlier
  /// the same local day.
  static Future<void> copyLatest(AppDatabase db, ExchangeRates rates) async {
    final day = CalendarDate.local(rates.fetchedAt);
    await (db.delete(db.datedRates)
          ..where((r) => r.kind.equals(_latest) & r.day.equals(day.toString())))
        .go();
    await _insert(db, _latest, day, rates);
  }

  /// Whether [kept], read from this store, holds what [saved] would have
  /// been kept as: the same base and fetch time, and each rate [saved] has
  /// that an exact ratio can hold at the same ratio, with none beside it.
  static bool keeps(ExchangeRates? kept, ExchangeRates saved) {
    if (kept == null ||
        kept.base != saved.base ||
        !kept.fetchedAt.toUtc().isAtSameMomentAs(saved.fetchedAt.toUtc())) {
      return false;
    }
    final want = {
      for (final MapEntry(key: code, value: rate) in saved.rates.entries)
        code: ?ExactRate.of(rate),
    };
    return kept.rates.length == want.length &&
        want.entries.every(
          (e) => switch (kept.rates[e.key]) {
            final double got => ExactRate.of(got) == e.value,
            null => false,
          },
        );
  }

  static Future<void> _insert(
    AppDatabase db,
    String kind,
    CalendarDate day,
    ExchangeRates rates,
  ) => db.batch((b) {
    b.insertAll(db.datedRates, [
      for (final MapEntry(key: code, value: rate) in rates.rates.entries)
        if (ExactRate.of(rate) case final exact?)
          DatedRatesCompanion.insert(
            kind: kind,
            day: day.toString(),
            base: rates.base,
            currency: code,
            rateNumerator: exact.numerator,
            rateDenominator: exact.denominator,
            fetchedAt: rates.fetchedAt,
          ),
    ], mode: InsertMode.insertOrIgnore);
  });

  /// The rates the person set: one base unit buys that much of a currency.
  static Future<Map<String, double>> own(AppDatabase db) async => {
    for (final r in await db.select(db.ownRates).get())
      r.currency: ExactRate(r.rateNumerator, r.rateDenominator).value,
  };

  /// Makes [rates] the person's own rates against [base]: one for a
  /// currency no longer in them is taken out, as the setting it replaces
  /// was written whole. [setAt] is when; null for rates kept from before.
  static Future<void> setOwn(
    AppDatabase db,
    String base,
    Map<String, double> rates, {
    DateTime? setAt,
  }) => db.transaction(() async {
    final before = {
      for (final r in await db.select(db.ownRates).get()) r.currency: r,
    };
    final exact = {
      for (final MapEntry(key: code, value: rate) in rates.entries)
        code: ?ExactRate.of(rate),
    };
    await (db.delete(
      db.ownRates,
    )..where((r) => r.currency.isNotIn(exact.keys))).go();
    for (final MapEntry(key: code, value: e) in exact.entries) {
      final was = before[code];
      // Unchanged: kept as it is, with when it was set.
      if (was != null &&
          was.base == base &&
          ExactRate(was.rateNumerator, was.rateDenominator) == e) {
        continue;
      }
      await db
          .into(db.ownRates)
          .insertOnConflictUpdate(
            OwnRatesCompanion.insert(
              currency: code,
              base: base,
              rateNumerator: e.numerator,
              rateDenominator: e.denominator,
              setAt: Value(setAt),
            ),
          );
    }
  });
}
