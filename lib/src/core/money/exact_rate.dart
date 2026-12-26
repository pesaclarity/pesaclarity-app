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
