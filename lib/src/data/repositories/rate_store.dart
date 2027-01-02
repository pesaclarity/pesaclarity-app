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
    final set =
        await (db.select(db.datedRates)
              ..where((r) => r.kind.equals(_latest) & r.day.equals(newest.day))
              ..orderBy([(r) => OrderingTerm.asc(r.id)]))
            .get();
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

  /// One set of rates: the rows against the base of the first kept
  /// ([set] is in the order kept). A row against another base is left out,
  /// never read as if it were against this one.
  static ExchangeRates _ratesOf(List<DatedRateRow> set) {
    final base = set.first.base;
    return ExchangeRates(
      base: base,
      rates: {
        for (final r in set)
          if (r.base == base)
            r.currency: ExactRate(r.rateNumerator, r.rateDenominator).value,
      },
      fetchedAt: set.first.fetchedAt.toUtc(),
    );
  }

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

  /// [rates] as [day]'s in [DatedRates], as [copyDay] does, and for a day
  /// that already has some rates against the same base, each currency of
  /// [rates] it lacks; one it has is never replaced. A day kept against
  /// another base is left as it is. For the upgrade from `rate_snapshots`
  /// (version 116), which kept the same day whole.
  static Future<void> completeDay(
    AppDatabase db,
    CalendarDate day,
    ExchangeRates rates,
  ) async {
    final kept = await (db.select(
      db.datedRates,
    )..where((r) => r.kind.equals(_day) & r.day.equals(day.toString()))).get();
    if (kept.isEmpty) return _insert(db, _day, day, rates);
    if (kept.any((r) => r.base != rates.base)) return;
    final have = {for (final r in kept) r.currency};
    await _insert(
      db,
      _day,
      day,
      ExchangeRates(
        base: rates.base,
        rates: {
          for (final MapEntry(key: code, value: rate) in rates.rates.entries)
            if (!have.contains(code)) code: rate,
        },
        fetchedAt: rates.fetchedAt,
      ),
    );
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

  /// Whether [kept], read from this store, holds all of [saved]: the same
  /// base and fetch time, and each rate [saved] has at the same ratio, with
  /// none beside it. False when a rate of [saved] is one an exact ratio
  /// cannot hold ([unstorable]): the store could not keep it.
  static bool keeps(ExchangeRates? kept, ExchangeRates saved) {
    if (kept == null ||
        unstorable(saved.rates) ||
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

  /// Whether any of [rates] is one the store cannot keep: not a positive
  /// rate a 64-bit exact ratio holds ([ExactRate.of]), or not against a
  /// three-letter code.
  static bool unstorable(Map<String, double> rates) => rates.entries.any(
    (e) => e.key.length != 3 || ExactRate.of(e.value) == null,
  );

  static Future<void> _insert(
    AppDatabase db,
    String kind,
    CalendarDate day,
    ExchangeRates rates,
  ) => db.batch((b) {
    b.insertAll(db.datedRates, [
      for (final MapEntry(key: code, value: rate) in rates.rates.entries)
        if (ExactRate.of(rate) case final exact?
            when code.length == 3 && rates.base.length == 3)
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

  /// The rates the person set: one [base] unit buys that much of a
  /// currency. Only rows against [base] are read; a row against another
  /// base is left out, never read as if it were against [base]. With no
  /// [base], the rows against the base most of them share (the first by
  /// code on a tie), so rates against two bases are never mixed.
  static Future<Map<String, double>> own(AppDatabase db, {String? base}) async {
    final rows = await db.select(db.ownRates).get();
    final against = base ?? _commonBase(rows);
    return {
      for (final r in rows)
        if (r.base == against)
          r.currency: ExactRate(r.rateNumerator, r.rateDenominator).value,
    };
  }

  static String? _commonBase(List<OwnRateRow> rows) {
    final count = <String, int>{};
    for (final r in rows) {
      count[r.base] = (count[r.base] ?? 0) + 1;
    }
    String? best;
    for (final MapEntry(key: b, value: n) in count.entries) {
      if (best == null ||
          n > count[best]! ||
          (n == count[best]! && b.compareTo(best) < 0)) {
        best = b;
      }
    }
    return best;
  }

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
        if (code.length == 3) code: ?ExactRate.of(rate),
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
