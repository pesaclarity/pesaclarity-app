import 'money.dart';

/// An exchange rate kept as an exact ratio of two positive integers
/// ([numerator] over [denominator]), never as a float (DB-42, C7).
///
/// A rate the app holds as a double is kept as the decimal it prints as,
/// the shortest that reads back as the same double: 0.0077519 is 77519 over
/// 10,000,000. So the ratio is exact, and [value] gives back the very
/// double it was made from. A rate with more than 18 decimal places (none
/// that a rates service publishes) is kept to 18, the most a 64-bit
/// denominator holds.
class ExactRate {
  const ExactRate(this.numerator, this.denominator)
    : assert(numerator > 0 && denominator > 0);

  final int numerator;
  final int denominator;

  static const _maxScale = 18;

  /// [rate] as an exact ratio; null when it is not a positive, finite
  /// number a 64-bit ratio can hold.
  static ExactRate? of(double rate) {
    if (!rate.isFinite || rate <= 0) return null;
    final text = rate.toString().toLowerCase();
    final parts = text.split('e');
    final mantissa = parts.first;
    final exponent = parts.length > 1 ? int.parse(parts[1]) : 0;
    final dot = mantissa.indexOf('.');
    final decimals = dot < 0 ? 0 : mantissa.length - dot - 1;
    var digits = BigInt.parse(mantissa.replaceFirst('.', ''));
    var scale = decimals - exponent;
    // Trailing zeros say nothing: 12.50 is 125 over 10.
    while (scale > 0 && digits > BigInt.zero && digits % _ten == BigInt.zero) {
      digits ~/= _ten;
      scale--;
    }
    if (scale < 0) {
      digits *= _ten.pow(-scale);
      scale = 0;
    }
    if (scale > _maxScale) {
      // Kept to 18 places, rounded half up.
      final drop = _ten.pow(scale - _maxScale);
      digits = (digits + drop ~/ BigInt.two) ~/ drop;
      scale = _maxScale;
    }
    if (digits <= BigInt.zero || digits > _maxInt) return null;
    return ExactRate(digits.toInt(), _ten.pow(scale).toInt());
  }

  /// The rate one unit of [fromCurrency] bought in [toCurrency] when
  /// [fromMinor] of it became [toMinor]: exact, from the two amounts
  /// themselves (Phase 1, FX-1). Null when either is not positive or the
  /// ratio, in lowest terms, does not fit 64 bits.
  static ExactRate? fromAmounts({
    required int fromMinor,
    required String fromCurrency,
    required int toMinor,
    required String toCurrency,
  }) {
    if (fromMinor <= 0 || toMinor <= 0) return null;
    // (to / 10^dt) / (from / 10^df) = to·10^df / (from·10^dt).
    final n = BigInt.from(toMinor) * _ten.pow(minorUnitDigits(fromCurrency));
    final d = BigInt.from(fromMinor) * _ten.pow(minorUnitDigits(toCurrency));
    return _lowest(n, d);
  }

  /// The exact rate a transaction keeps ([numerator] over [denominator]),
  /// when it still agrees with the millionths kept beside it ([micros]):
  /// a writer that changed only the millionths leaves a ratio that no
  /// longer agrees, which is then not read. Null otherwise.
  static ExactRate? kept({int? micros, int? numerator, int? denominator}) {
    if (micros == null || numerator == null || denominator == null) {
      return null;
    }
    if (numerator <= 0 || denominator <= 0) return null;
    final rate = ExactRate(numerator, denominator);
    return (rate.micros - micros).abs() <= 1 ? rate : null;
  }

  /// This rate in lowest terms.
  ExactRate get reduced =>
      _lowest(BigInt.from(numerator), BigInt.from(denominator)) ?? this;

  /// The other way round: what one unit of the second currency bought of
  /// the first.
  ExactRate get inverse => ExactRate(denominator, numerator);

  /// This rate in millionths, rounded once, half away from zero: the
  /// `fx_rate_micros` column kept beside the exact one for one release.
  int get micros => mulDivRound(numerator, 1000000, denominator);

  /// [value] times [numerator] over [denominator], rounded once, half away
  /// from zero, with no overflow on the way.
  static int mulDivRound(int value, int numerator, int denominator) =>
      roundRatio(
        BigInt.from(value) * BigInt.from(numerator),
        BigInt.from(denominator),
      );

  /// [n] over [d] (d > 0) rounded half away from zero.
  static int roundRatio(BigInt n, BigInt d) {
    final v = (n.abs() * BigInt.two + d) ~/ (d * BigInt.two);
    return (n.isNegative ? -v : v).toInt();
  }

  /// [n] over [d] in lowest terms; null when either is not positive or
  /// the ratio does not fit 64 bits.
  static ExactRate? ratio(BigInt n, BigInt d) => _lowest(n, d);

  static ExactRate? _lowest(BigInt n, BigInt d) {
    if (n <= BigInt.zero || d <= BigInt.zero) return null;
    final g = n.gcd(d);
    final a = n ~/ g;
    final b = d ~/ g;
    if (a > _maxInt || b > _maxInt) return null;
    return ExactRate(a.toInt(), b.toInt());
  }

  static final _ten = BigInt.from(10);
  static final _maxInt = BigInt.parse('9223372036854775807');

  /// The rate as the app computes with it: for a ratio [of] made, the
  /// double it was made from.
  double get value {
    var scale = 0;
    var d = denominator;
    while (d > 1 && d % 10 == 0) {
      d ~/= 10;
      scale++;
    }
    // A power of ten: read as the decimal it is, so it rounds once.
    if (d == 1) return double.parse('${numerator}e-$scale');
    return numerator / denominator;
  }

  @override
  bool operator ==(Object other) =>
      other is ExactRate &&
      BigInt.from(other.numerator) * BigInt.from(denominator) ==
          BigInt.from(numerator) * BigInt.from(other.denominator);

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => '$numerator/$denominator';
}
