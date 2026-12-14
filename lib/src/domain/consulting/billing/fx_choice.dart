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

/// An invalid rate: missing, zero, negative, not a number or too fine.
class InvalidRateError extends ArgumentError {
  InvalidRateError(Object? value) : super.value(value, 'rate', 'invalid');
}

/// Parses a decimal rate such as `147.34` exactly into millionths.
/// Rejects empty, zero, negative, NaN, exponents and more than six
/// decimals: never a float.
int parseRateMicros(String text) {
  final t = text.trim().replaceAll(',', '');
  final m = RegExp(r'^(\d{1,9})(?:\.(\d{1,6}))?$').firstMatch(t);
  if (m == null) throw InvalidRateError(text);
  final micros =
      int.parse(m[1]!) * 1000000 + int.parse((m[2] ?? '').padRight(6, '0'));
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

/// [amountMinor] of [from] in minor units of [to] at 1 [from] =
/// [rateMicros] / 1e6 [to], minding each currency's minor digits (JPY 0,
/// KWD 3), rounded half up once.
int convertMinor(int amountMinor, String from, String to, int rateMicros) {
  var num = amountMinor * checkRateMicros(rateMicros);
  var den = 1000000;
  final shift = minorUnitDigits(to) - minorUnitDigits(from);
  for (var i = 0; i < shift; i++) {
    num *= 10;
  }
  for (var i = 0; i < -shift; i++) {
    den *= 10;
  }
  final sign = num < 0 ? -1 : 1;
  return sign * ((num.abs() + den ~/ 2) ~/ den);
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
  }) : rateMicros = checkRateMicros(rateMicros);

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
  }) {
    final typed = parseRateMicros(text);
    final micros = inverse ? (1000000000000 + typed ~/ 2) ~/ typed : typed;
    return RateChoice(
      from: from,
      to: to,
      rateMicros: micros,
      source: source,
      effectiveFrom: effectiveFrom,
      enteredText: text.trim(),
      enteredInverse: inverse,
    );
  }

  final String from;
  final String to;
  final int rateMicros;
  final RateSource source;
  final CalendarDate effectiveFrom;
  final String? enteredText;
  final bool enteredInverse;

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

  RateChoice of(PreferredRate p, RateSource s) => RateChoice(
    from: from,
    to: to,
    rateMicros: p.rateMicros,
    source: s,
    effectiveFrom: p.effectiveFrom,
  );
  final e = engagementId == null
      ? null
      : best((p) => p.engagementId == engagementId);
  if (e != null) return of(e, RateSource.engagement);
  final c = clientId == null
      ? null
      : best((p) => p.clientId == clientId && p.engagementId == null);
  if (c != null) return of(c, RateSource.client);
  if (lastUsed != null && lastUsed.from == from && lastUsed.to == to) {
    return lastUsed;
  }
  return online;
}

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
  var num = receivedMinor * 1000000;
  var den = appliedMinor;
  final shift = minorUnitDigits(from) - minorUnitDigits(to);
  for (var i = 0; i < shift; i++) {
    num *= 10;
  }
  for (var i = 0; i < -shift; i++) {
    den *= 10;
  }
  return (num + den ~/ 2) ~/ den;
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
        : (_costMinor * amountMinor + _amountMinor ~/ 2) ~/ _amountMinor;
    _amountMinor -= amountMinor;
    _costMinor -= cost;
    return receivedBaseMinor - cost;
  }
}
