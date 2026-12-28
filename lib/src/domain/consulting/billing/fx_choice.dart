import '../../../core/money/currency_data.dart';
import '../../../core/money/money.dart';
import '../../time/calendar.dart';

// Consultant-controlled exchange rates (doc 16 §5.1). Rates are exact
// decimals held as integer millionths; nothing here reaches the network.

/// Where a rate came from.
enum RateSource {
  manual,
  engagement,
  client,
  previous,

  /// Only when the person asked for it; a suggestion, never required.
  online,

  /// The statutory basis (tax engine): CBK on the receipt day.
  statutory,
}

/// What a rate is used for; each is kept and traced apart.
enum RatePurpose { fees, reimbursement, settlement, statutory }

/// An invalid rate: missing, zero, negative, not a number, too fine, or
/// typed with a separator that could mean two things.
class InvalidRateError extends ArgumentError {
  InvalidRateError(Object? value, [String reason = 'invalid'])
    : super.value(value, 'rate', reason);
}

/// Which mark separates the decimals in a typed rate. The other mark (and
/// a space) may only group thousands, in threes.
enum RateDecimal {
  /// `1,234.56`
  point,

  /// `1.234,56`
  comma,
}

/// Parses a decimal rate such as `147.34` exactly into millionths, with
/// [decimal] saying which mark is the decimal one. A grouping mark is
/// accepted only in groups of three (`1,234.5`), so `147,34` with a
/// decimal point, or `1,47.34`, is refused instead of silently becoming
/// 14,734 or 147.34. Rejects empty, zero, negative, NaN, exponents and
/// more than six decimals: never a float.
int parseRateMicros(String text, {RateDecimal decimal = RateDecimal.point}) {
  final dot = decimal == RateDecimal.point ? '.' : ',';
  final group = decimal == RateDecimal.point ? ',' : '.';
  final t = text.trim().replaceAll(RegExp(r'[ \u00a0\u202f]'), ' ');
  final parts = t.split(dot);
  if (t.isEmpty || parts.length > 2) throw InvalidRateError(text);
  final whole = parts.first;
  final frac = parts.length == 2 ? parts[1] : '';
  if (parts.length == 2 && !RegExp(r'^\d{1,6}$').hasMatch(frac)) {
    throw InvalidRateError(text, 'at most six decimals after "$dot"');
  }
  final grouped = whole.contains(group) || whole.contains(' ');
  final groups = RegExp('^\\d{1,3}(?:[${RegExp.escape(group)} ]\\d{3})+\$');
  if (grouped && !groups.hasMatch(whole)) {
    final mark = group == ',' ? 'comma' : 'dot';
    throw InvalidRateError(
      text,
      'a $mark only groups thousands here; the decimal mark is "$dot"',
    );
  }
  final digits = whole.replaceAll(RegExp('[${RegExp.escape(group)} ]'), '');
  if (!RegExp(r'^\d{1,9}$').hasMatch(digits)) throw InvalidRateError(text);
  final micros = int.parse(digits) * 1000000 + int.parse(frac.padRight(6, '0'));
  if (micros <= 0) throw InvalidRateError(text);
  return micros;
}

/// Checks a rate already in millionths.
int checkRateMicros(int? micros) {
  if (micros == null || micros <= 0) throw InvalidRateError(micros);
  return micros;
}

/// `147.34` from millionths, exact.
String formatRateMicros(int micros) {
  final whole = micros ~/ 1000000;
  var frac = (micros % 1000000).toString().padLeft(6, '0');
  frac = frac.replaceFirst(RegExp(r'0+$'), '');
  return frac.isEmpty ? '$whole' : '$whole.$frac';
}

/// The product of [numerators] over the product of [denominators],
/// exact past 64 bits (every factor goes into BigInt before any
/// multiplication), rounded half away from zero once. Throws when a
/// denominator is zero or the result does not fit in 64 bits.
int ratioRound(List<int> numerators, List<int> denominators) {
  var n = BigInt.one;
  for (final f in numerators) {
    n *= BigInt.from(f);
  }
  var d = BigInt.one;
  for (final f in denominators) {
    if (f == 0) throw ArgumentError.value(f, 'denominator', 'is zero');
    d *= BigInt.from(f);
  }
  final negative = n.isNegative != d.isNegative && n != BigInt.zero;
  final q = (n.abs() + d.abs() ~/ BigInt.two) ~/ d.abs();
  final out = negative ? -q : q;
  if (!out.isValidInt) throw ArgumentError.value(out, 'result', 'too large');
  return out.toInt();
}

/// `a × b ÷ c`, exact past 64 bits, rounded half away from zero once.
/// Throws when [c] is zero or the result does not fit in 64 bits.
int mulDivRound(int a, int b, int c) {
  if (c == 0) throw ArgumentError.value(c, 'c', 'division by zero');
  return ratioRound([a, b], [c]);
}

/// 10 to the power of [n] (n is a currency's minor digits, at most 4).
int _pow10(int n) {
  var out = 1;
  for (var i = 0; i < n; i++) {
    out *= 10;
  }
  return out;
}

/// [amountMinor] of [from] in minor units of [to] at 1 [from] =
/// [rateMicros] / 1e6 [to], minding each currency's minor digits (JPY 0,
/// KWD 3), rounded half away from zero once, without overflow.
int convertMinor(int amountMinor, String from, String to, int rateMicros) {
  final shift = minorUnitDigits(to) - minorUnitDigits(from);
  return ratioRound(
    [amountMinor, checkRateMicros(rateMicros), _pow10(shift > 0 ? shift : 0)],
    [1000000, _pow10(shift < 0 ? -shift : 0)],
  );
}

/// [amountMinor] of [from] in minor units of [to] when the rate is kept
/// the other way round: 1 [to] = [inverseRateMicros] / 1e6 [from]. Exact
/// (one BigInt division, rounded half away from zero once), never via a
/// floating-point inverse. Throws [InvalidRateError] for a missing, zero
/// or negative rate, and [ArgumentError] when the result does not fit.
int convertMinorByInverse(
  int amountMinor,
  String from,
  String to,
  int inverseRateMicros,
) {
  final shift = minorUnitDigits(to) - minorUnitDigits(from);
  return ratioRound(
    [amountMinor, 1000000, _pow10(shift > 0 ? shift : 0)],
    [checkRateMicros(inverseRateMicros), _pow10(shift < 0 ? -shift : 0)],
  );
}

/// [amountMinor] of [from] in minor units of [to] at a kept rate: by the
/// figure typed the other way round when [inverseMicros] is kept and still
/// names [rateMicros], so a typed "1 [to] = x [from]" converts exactly
/// (Phase 1, FX-7); otherwise at [rateMicros].
int convertKept(
  int amountMinor,
  String from,
  String to,
  int rateMicros,
  int? inverseMicros,
) {
  if (inverseMicros != null &&
      inverseMicros > 0 &&
      mulDivRound(1000000, 1000000, inverseMicros) == rateMicros) {
    return convertMinorByInverse(amountMinor, from, to, inverseMicros);
  }
  return convertMinor(amountMinor, from, to, rateMicros);
}

/// A currency code that is not a known ISO 4217 code, or a pair whose two
/// sides are the same currency.
class InvalidCurrencyError extends ArgumentError {
  InvalidCurrencyError(Object? value, String reason)
    : super.value(value, 'currency', reason);
}

/// Checks a rate's pair: two different, known ISO 4217 codes.
void checkCurrencyPair(String from, String to) {
  for (final c in [from, to]) {
    if (!currencyCatalogue.containsKey(c)) {
      throw InvalidCurrencyError(c, 'not a known ISO 4217 code');
    }
  }
  if (from == to) {
    throw InvalidCurrencyError('$from/$to', 'a rate needs two currencies');
  }
}

/// A rate offered or chosen: 1 [from] = rate [to].
class RateChoice {
  RateChoice({
    required this.from,
    required this.to,
    required int rateMicros,
    required this.source,
    required this.effectiveFrom,
    this.enteredText,
    this.enteredInverse = false,
    this.typedRateMicros,
    this.enteredDecimal,
  }) : rateMicros = checkRateMicros(rateMicros) {
    checkCurrencyPair(from, to);
  }

  /// A rate as the person typed it. Typed the other way round (1 [to] =
  /// [text] [from], owner default 4), it is kept canonically as 1 [from]
  /// in [to], to six decimals, with the typed figure and direction kept.
  factory RateChoice.entered({
    required String from,
    required String to,
    required String text,
    required CalendarDate effectiveFrom,
    bool inverse = false,
    RateSource source = RateSource.manual,
    RateDecimal decimal = RateDecimal.point,
  }) {
    final typed = parseRateMicros(text, decimal: decimal);
    final micros = inverse ? mulDivRound(1000000, 1000000, typed) : typed;
    return RateChoice(
      from: from,
      to: to,
      rateMicros: micros,
      source: source,
      effectiveFrom: effectiveFrom,
      enteredText: text.trim(),
      enteredInverse: inverse,
      typedRateMicros: typed,
      enteredDecimal: decimal,
    );
  }

  final String from;
  final String to;
  final int rateMicros;
  final RateSource source;
  final CalendarDate effectiveFrom;
  final String? enteredText;
  final bool enteredInverse;

  /// The rate exactly as parsed when typed, in millionths, in the
  /// direction typed (1 [to] in [from] when [enteredInverse]); null when
  /// the rate was not typed. Kept from the parse, never re-parsed.
  final int? typedRateMicros;

  /// The figure typed the other way round, in millionths; null when the
  /// rate was typed as 1 [from] in [to].
  int? get inverseMicros => enteredInverse ? typedRateMicros : null;

  /// The decimal mark the rate was typed with; null when not typed.
  final RateDecimal? enteredDecimal;

  /// Pair, direction, rate, source and date, as always shown.
  String get label =>
      '1 $from = ${formatRateMicros(rateMicros)} $to · ${source.name} · '
      '$effectiveFrom';
}

/// A preferred rate set for an engagement or a client from a date.
class PreferredRate {
  const PreferredRate({
    required this.from,
    required this.to,
    required this.rateMicros,
    required this.effectiveFrom,
    this.engagementId,
    this.clientId,
  });

  final String from;
  final String to;
  final int rateMicros;
  final CalendarDate effectiveFrom;
  final int? engagementId;
  final int? clientId;
}

/// The rates on offer for one pair on one day, each apart: engagement,
/// client and last used come from the phone (offline); [online] is
/// there only when the person asked for one, and is never applied by
/// itself.
class RateOptions {
  const RateOptions({this.engagement, this.client, this.lastUsed, this.online});

  final RateChoice? engagement;
  final RateChoice? client;
  final RateChoice? lastUsed;
  final RateChoice? online;

  /// Engagement, then client, then last used, then online; null means
  /// manual entry.
  RateChoice? get suggested => engagement ?? client ?? lastUsed ?? online;
}

/// The options for [from]→[to] on [on] (see [RateOptions]).
RateOptions rateOptions({
  required String from,
  required String to,
  required CalendarDate on,
  required Iterable<PreferredRate> preferred,
  int? engagementId,
  int? clientId,
  RateChoice? lastUsed,
  RateChoice? online,
}) {
  PreferredRate? best(bool Function(PreferredRate) scope) {
    PreferredRate? found;
    for (final p in preferred) {
      if (p.from != from || p.to != to || !scope(p)) continue;
      if (p.effectiveFrom.isAfter(on)) continue;
      if (found == null || !p.effectiveFrom.isBefore(found.effectiveFrom)) {
        found = p;
      }
    }
    return found;
  }

  RateChoice? of(PreferredRate? p, RateSource s) => p == null
      ? null
      : RateChoice(
          from: from,
          to: to,
          rateMicros: p.rateMicros,
          source: s,
          effectiveFrom: p.effectiveFrom,
        );
  return RateOptions(
    engagement: engagementId == null
        ? null
        : of(
            best((p) => p.engagementId == engagementId),
            RateSource.engagement,
          ),
    client: clientId == null
        ? null
        : of(
            best((p) => p.clientId == clientId && p.engagementId == null),
            RateSource.client,
          ),
    lastUsed: lastUsed != null && lastUsed.from == from && lastUsed.to == to
        ? lastUsed
        : null,
    online: online,
  );
}

/// The suggested rate for [from]→[to] on [on]: engagement rate, then
/// client rate, then the last used for the pair; null means manual entry.
/// [online] is offered only when the person asked for it and nothing
/// else is known; it never blocks anything.
RateChoice? suggestRate({
  required String from,
  required String to,
  required CalendarDate on,
  required Iterable<PreferredRate> preferred,
  int? engagementId,
  int? clientId,
  RateChoice? lastUsed,
  RateChoice? online,
}) => rateOptions(
  from: from,
  to: to,
  on: on,
  preferred: preferred,
  engagementId: engagementId,
  clientId: clientId,
  lastUsed: lastUsed,
  online: online,
).suggested;

/// The settlement rate implied by [receivedMinor] of [to] arriving for
/// [appliedMinor] of [from] (owner default 1), to six decimals.
int impliedRateMicros(
  int appliedMinor,
  String from,
  int receivedMinor,
  String to,
) {
  if (appliedMinor <= 0 || receivedMinor <= 0) {
    throw InvalidRateError(receivedMinor);
  }
  final shift = minorUnitDigits(from) - minorUnitDigits(to);
  return ratioRound(
    [receivedMinor, 1000000, _pow10(shift > 0 ? shift : 0)],
    [appliedMinor, _pow10(shift < 0 ? -shift : 0)],
  );
}

/// A foreign-currency balance carried at its base-currency cost, by
/// weighted average (an accounting choice, doc 16 §5.1). Realised FX is
/// measured when it is converted; revaluation is never posted.
class ForeignHolding {
  ForeignHolding(this.currency, this.base);

  final String currency;
  final String base;
  int _amountMinor = 0;
  int _costMinor = 0;

  int get amountMinor => _amountMinor;

  /// Carrying cost in [base].
  int get costMinor => _costMinor;

  /// [amountMinor] of [currency] came in, worth [baseCostMinor] in [base].
  void add(int amountMinor, int baseCostMinor) {
    if (amountMinor <= 0) throw ArgumentError.value(amountMinor);
    _amountMinor += amountMinor;
    _costMinor += baseCostMinor;
  }

  /// Converts [amountMinor] out for [receivedBaseMinor] of [base];
  /// returns the realised gain (positive) or loss against the carrying
  /// cost, which leaves with the amount pro rata.
  int convert(int amountMinor, int receivedBaseMinor) {
    if (amountMinor <= 0 || amountMinor > _amountMinor) {
      throw StateError('More than is held');
    }
    final cost = amountMinor == _amountMinor
        ? _costMinor
        : mulDivRound(_costMinor, amountMinor, _amountMinor);
    _amountMinor -= amountMinor;
    _costMinor -= cost;
    return receivedBaseMinor - cost;
  }
}
