import '../../domain/time/calendar.dart';
import 'currency_data.dart';
import 'exact_rate.dart';
import 'money.dart';

/// Exchange rates as a rates service publishes them: one [base] unit buys
/// `rates[code]` of each other currency.
class ExchangeRates {
  const ExchangeRates({
    required this.base,
    required this.rates,
    required this.fetchedAt,
  });

  /// Reads a rates service's JSON: a `rates` (or `conversion_rates`) object
  /// of currency codes to positive numbers, and the base under `base_code`
  /// or `base`. Null when it is not that shape.
  static ExchangeRates? fromJson(Object? json, {required DateTime fetchedAt}) {
    if (json is! Map) return null;
    final base = json['base_code'] ?? json['base'];
    final raw = json['rates'] ?? json['conversion_rates'];
    if (base is! String || raw is! Map) return null;
    final rates = <String, double>{};
    for (final MapEntry(:key, :value) in raw.entries) {
      if (key is String && value is num && value > 0) {
        rates[key.toUpperCase()] = value.toDouble();
      }
    }
    if (rates.isEmpty) return null;
    return ExchangeRates(
      base: base.toUpperCase(),
      rates: {...rates, base.toUpperCase(): 1},
      fetchedAt: fetchedAt.toUtc(),
    );
  }

  /// As saved by [toJson].
  static ExchangeRates? fromSaved(Map<String, Object?> json) {
    final at = DateTime.tryParse('${json['fetchedAt']}');
    return at == null ? null : fromJson(json, fetchedAt: at);
  }

  final String base;
  final Map<String, double> rates;
  final DateTime fetchedAt;

  Map<String, Object?> toJson() => {
    'base': base,
    'rates': rates,
    'fetchedAt': fetchedAt.toIso8601String(),
  };

  /// How much of [code] one unit of [from] buys, or null when either is
  /// missing.
  double? rate(String from, String code) {
    final a = rates[from];
    final b = rates[code];
    return a == null || b == null ? null : b / a;
  }

  /// [rate] exactly: the ratio of the two rates as kept, each the decimal
  /// it was kept as ([ExactRate.of]), so no float on the way (Phase 1,
  /// FX-2). Null when either is missing or past 64 bits.
  ExactRate? exactRate(String from, String code) {
    // Worked out once per pair of each set of rates: the books ask often.
    final known = (_crossRates[this] ??= {})[from] ??= {};
    if (known.containsKey(code)) return known[code];
    return known[code] = _exactRate(from, code);
  }

  ExactRate? _exactRate(String from, String code) {
    final a = rates[from];
    final b = rates[code];
    if (a == null || b == null) return null;
    if (from == code) return const ExactRate(1, 1);
    final x = exactOf(a);
    final y = exactOf(b);
    if (x == null || y == null) return null;
    return ExactRate.ratio(
      BigInt.from(y.numerator) * BigInt.from(x.denominator),
      BigInt.from(y.denominator) * BigInt.from(x.numerator),
    );
  }
}

/// One day's rates, kept so that amounts from that day convert at them.
class DayRates {
  const DayRates(this.day, this.rates);

  final CalendarDate day;
  final ExchangeRates rates;
}

/// The rates kept day by day, oldest first.
class RateHistory {
  RateHistory(Iterable<DayRates> days)
    : days = List.unmodifiable(
        <DayRates>[...days]
          ..sort((DayRates a, DayRates b) => a.day.compareTo(b.day)),
      );

  static final empty = RateHistory(const []);

  final List<DayRates> days;

  bool get isEmpty => days.isEmpty;

  /// The rates for [day]: its own, else the closest earlier day's, else the
  /// oldest kept, which come from after it. Null when none are kept.
  DayRates? on(CalendarDate day) {
    if (days.isEmpty) return null;
    var low = 0;
    var high = days.length - 1;
    DayRates? found;
    while (low <= high) {
      final mid = (low + high) ~/ 2;
      if (days[mid].day.isAfter(day)) {
        high = mid - 1;
      } else {
        found = days[mid];
        low = mid + 1;
      }
    }
    return found ?? days.first;
  }
}

/// Where the rate for an amount came from.
enum RateKind {
  /// The person's own rate for the currency.
  own,

  /// The rate the person got for this payment.
  got,

  /// The rates kept on the payment's day.
  sameDay,

  /// The rates of the closest earlier day.
  earlierDay,

  /// The oldest rates kept, from after the payment's day: approximate.
  approximate,

  /// The latest rates, when none are kept by day.
  latest,
}

/// An amount converted into the base currency: [baseMinor], at a rate where
/// one base unit buys [baseBuys] of the amount's currency, chosen as [kind]
/// from [day]'s rates (null for the person's own rates).
class Converted {
  const Converted({
    required this.baseMinor,
    required this.baseBuys,
    required this.kind,
    this.day,
  });

  final int baseMinor;
  final double baseBuys;
  final RateKind kind;
  final CalendarDate? day;
}

/// [minor] units of [from] in minor units of [to], when one [from] buys
/// [rate] of [to].
int convertMinor(
  int minor, {
  required String from,
  required String to,
  required double rate,
}) {
  final value =
      minor *
      rate *
      CurrencyConverter._pow10(minorUnitDigits(to)) /
      CurrencyConverter._pow10(minorUnitDigits(from));
  return value.round();
}

/// [ExactRate.of] [rate], remembered: the same few rates come up for
/// every amount (Phase 1, FX-2).
ExactRate? exactOf(double rate) {
  if (_exactOf.length > 4096) _exactOf.clear();
  if (_exactOf.containsKey(rate)) return _exactOf[rate];
  return _exactOf[rate] = ExactRate.of(rate);
}

final _exactOf = <double, ExactRate?>{};
final _crossRates = Expando<Map<String, Map<String, ExactRate?>>>();

/// Powers of ten up to 10^3 (under 2^10): with an amount times a rate
/// under 2^50 and a denominator under 2^50, every step stays under 2^62.
const _tens = [1, 10, 100, 1000];

/// [minor] units of [from] in minor units of [to], when one [from] buys
/// exactly [rate] of [to]: integer arithmetic, rounded once, half away from
/// zero (Phase 1, FX-1). No float on the way, so USD 1,000.00 at 130 is
/// KES 130,000.00, not 130,005.20.
int convertMinorExact(
  int minor, {
  required String from,
  required String to,
  required ExactRate rate,
}) {
  final toDigits = minorUnitDigits(to);
  final fromDigits = minorUnitDigits(from);
  // Small enough for 64-bit integers, which the books' amounts almost
  // always are: the same rounding, without BigInt.
  if (toDigits < _tens.length &&
      fromDigits < _tens.length &&
      minor.abs().bitLength + rate.numerator.bitLength <= 50 &&
      rate.denominator.bitLength <= 50) {
    final n = minor * rate.numerator * _tens[toDigits];
    final d = rate.denominator * _tens[fromDigits];
    final v = (n.abs() * 2 + d) ~/ (d * 2);
    return n < 0 ? -v : v;
  }
  final ten = BigInt.from(10);
  return ExactRate.roundRatio(
    BigInt.from(minor) *
        BigInt.from(rate.numerator) *
        ten.pow(minorUnitDigits(to)),
    BigInt.from(rate.denominator) * ten.pow(minorUnitDigits(from)),
  );
}

/// Converts amounts into the [base] currency, with the person's own rates
/// ([ownRates]: one base unit buys that much of a currency) taking
/// precedence over [rates]. With a [history], an amount converts at the
/// rates of its day.
class CurrencyConverter {
  const CurrencyConverter({
    required this.base,
    this.rates,
    this.ownRates = const {},
    this.history,
  });

  final String base;
  final ExchangeRates? rates;
  final Map<String, double> ownRates;
  final RateHistory? history;

  /// How much of [code] one [base] unit buys, or null when unknown.
  double? rateFor(String code) {
    if (code == base) return 1;
    return ownRates[code] ?? rates?.rate(base, code);
  }

  /// [rateFor] exactly, as the rate store keeps it (FX-2).
  ExactRate? _exactFor(String code) {
    if (code == base) return const ExactRate(1, 1);
    final own = ownRates[code];
    return own != null ? exactOf(own) : rates?.exactRate(base, code);
  }

  /// [minor] of [from] in the base, where one base unit buys [rate] of
  /// [from]: exactly when the rate is known exactly ([exact]), else as a
  /// double (FX-2).
  int _inBase(int minor, String from, double rate, ExactRate? exact) =>
      exact != null
      ? convertMinorExact(minor, from: from, to: base, rate: exact.inverse)
      : convertMinor(minor, from: from, to: base, rate: 1 / rate);

  /// How much of [code] one [base] unit bought at [when], and where that
  /// rate came from: the person's own rate, else the rates kept for that
  /// day ([history]), else the latest. Null when there is none.
  ///
  /// [exact] is the same rate as the rate store keeps it, an exact ratio,
  /// which conversions use (FX-2); null when it is past 64 bits.
  ({double rate, RateKind kind, CalendarDate? day, ExactRate? exact})? rateOn(
    String code,
    DateTime when,
  ) {
    if (code == base) {
      return (
        rate: 1,
        kind: RateKind.sameDay,
        day: null,
        exact: const ExactRate(1, 1),
      );
    }
    final own = ownRates[code];
    if (own != null) {
      return (rate: own, kind: RateKind.own, day: null, exact: exactOf(own));
    }
    final day = CalendarDate.local(when);
    final kept = history?.on(day);
    final keptRate = kept?.rates.rate(base, code);
    if (kept != null && keptRate != null) {
      return (
        rate: keptRate,
        kind: kept.day == day
            ? RateKind.sameDay
            : kept.day.isBefore(day)
            ? RateKind.earlierDay
            : RateKind.approximate,
        day: kept.day,
        exact: kept.rates.exactRate(base, code),
      );
    }
    final latest = rates;
    final latestRate = latest?.rate(base, code);
    if (latest == null || latestRate == null) return null;
    return (
      rate: latestRate,
      kind: RateKind.latest,
      day: CalendarDate.local(latest.fetchedAt),
      exact: latest.exactRate(base, code),
    );
  }

  /// [minor] units of [from], paid at [when], in the base currency. With
  /// [gotCurrency] and [gotRate] (one [gotCurrency] bought [gotRate] of
  /// [from], as the person got it), that rate is used, and [when]'s rate
  /// only to go on from [gotCurrency] to the base. Null with no rate.
  ///
  /// With [gotExact], the same rate kept exactly, it is used in place of
  /// [gotRate] for the step into [gotCurrency], so that step is exact.
  Converted? convert(
    int minor,
    String from,
    DateTime when, {
    String? gotCurrency,
    double? gotRate,
    ExactRate? gotExact,
  }) {
    if (gotCurrency != null && gotExact != null) gotRate = gotExact.value;
    if (gotCurrency != null && gotRate != null && gotRate > 0) {
      final inGot = gotExact != null
          ? convertMinorExact(
              minor,
              from: from,
              to: gotCurrency,
              rate: gotExact.inverse,
            )
          : convertMinor(minor, from: from, to: gotCurrency, rate: 1 / gotRate);
      final step = rateOn(gotCurrency, when);
      if (step == null) return null;
      return Converted(
        baseMinor: gotCurrency == base
            ? inGot
            : _inBase(inGot, gotCurrency, step.rate, step.exact),
        baseBuys: step.rate * gotRate,
        kind: RateKind.got,
        day: CalendarDate.local(when),
      );
    }
    final rate = rateOn(from, when);
    if (rate == null) return null;
    return Converted(
      baseMinor: _inBase(minor, from, rate.rate, rate.exact),
      baseBuys: rate.rate,
      kind: rate.kind,
      day: rate.day,
    );
  }

  /// [minor] units of [from], paid at [when], in [to], with how much of
  /// [from] one unit of [to] bought: at the rate the person got when it is
  /// against [to] ([gotCurrency] and [gotRate] as for [convert]), else
  /// through the base, as [convert] reads it, at [when]'s rates. Into the
  /// base it is [convert]. Null with no rate.
  ({int minor, double buys})? convertTo(
    int minor,
    String from,
    String to,
    DateTime when, {
    String? gotCurrency,
    double? gotRate,
    ExactRate? gotExact,
  }) {
    if (from == to) return (minor: minor, buys: 1);
    if (gotCurrency != null && gotExact != null) gotRate = gotExact.value;
    if (gotCurrency == to && gotRate != null && gotRate > 0) {
      return (
        minor: gotExact != null
            ? convertMinorExact(
                minor,
                from: from,
                to: to,
                rate: gotExact.inverse,
              )
            : convertMinor(minor, from: from, to: to, rate: 1 / gotRate),
        buys: gotRate,
      );
    }
    final inBase = convert(
      minor,
      from,
      when,
      gotCurrency: gotCurrency,
      gotRate: gotRate,
      gotExact: gotExact,
    );
    if (inBase == null) return null;
    if (to == base) return (minor: inBase.baseMinor, buys: inBase.baseBuys);
    final step = rateOn(to, when);
    if (step == null || step.rate <= 0) return null;
    return (
      minor: step.exact != null
          ? convertMinorExact(
              inBase.baseMinor,
              from: base,
              to: to,
              rate: step.exact!,
            )
          : convertMinor(inBase.baseMinor, from: base, to: to, rate: step.rate),
      buys: inBase.baseBuys / step.rate,
    );
  }

  /// [minor] units of [from] in base minor units, or null with no rate.
  int? toBase(int minor, String from) {
    if (from == base) return minor;
    final rate = rateFor(from);
    if (rate == null) return null;
    final exact = _exactFor(from);
    if (exact != null) return _inBase(minor, from, rate, exact);
    final fromDigits = minorUnitDigits(from);
    final baseDigits = minorUnitDigits(base);
    final value = minor / rate * _pow10(baseDigits) / _pow10(fromDigits);
    return value.round();
  }

  /// [minor] base units in [to] minor units, or null with no rate.
  int? fromBase(int minor, String to) {
    if (to == base) return minor;
    final rate = rateFor(to);
    if (rate == null) return null;
    final exact = _exactFor(to);
    if (exact != null) {
      return convertMinorExact(minor, from: base, to: to, rate: exact);
    }
    final value =
        minor *
        rate *
        _pow10(minorUnitDigits(to)) /
        _pow10(minorUnitDigits(base));
    return value.round();
  }

  static double _pow10(int n) {
    var v = 1.0;
    for (var i = 0; i < n; i++) {
      v *= 10;
    }
    return v;
  }
}

/// The currency of the phone's [region] (an ISO 3166 code such as `KE`), or
/// null when it is not known.
String? currencyOfRegion(String? region) =>
    region == null ? null : territoryCurrencies[region.toUpperCase()];

/// Whether [code] is a currency the app knows.
bool isKnownCurrency(String code) => currencyCatalogue.containsKey(code);

/// The base currency to use when the person has not chosen one: their
/// region's, else [BaseCurrency.code].
String suggestedCurrency(String? region) =>
    currencyOfRegion(region) ?? BaseCurrency.code;
