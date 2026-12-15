import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';

// Owner review at 827a676, item 3: a rate kept the other way round is
// applied exactly in BigInt, never through a floating-point inverse.
void main() {
  test('exact, rounded half away from zero once', () {
    // 1 KES = 0.008 USD: USD 100.00 is KES 12,500.00.
    expect(convertMinorByInverse(10000, 'USD', 'KES', 8000), 1250000);
    // 1 KES = 0.007752 USD: USD 263.35 is KES 33,971.88 (3397187.82).
    expect(convertMinorByInverse(26335, 'USD', 'KES', 7752), 3397188);
    // 5 / 2 = 2.5 rounds away from zero.
    expect(convertMinorByInverse(5, 'KES', 'KES', 2000000), 3);
    expect(convertMinorByInverse(-5, 'KES', 'KES', 2000000), -3);
  });

  test('minds minor digits (JPY 0, KWD 3)', () {
    // One JPY bought USD 0.0091 (9100 millionths):
    // USD 91.00 = JPY 10,000.
    expect(convertMinorByInverse(9100, 'USD', 'JPY', 9100), 10000);
    // 1 KWD bought 3.25 USD: USD 3.25 = KWD 1.000.
    expect(convertMinorByInverse(325, 'USD', 'KWD', 3250000), 1000);
  });

  test('a float inverse would drift; this does not', () {
    // 1 KES = 0.000003 USD: USD 1,000,000.00 x 1e6 / 3 cents.
    expect(convertMinorByInverse(100000000, 'USD', 'KES', 3), 33333333333333);
  });

  test('zero, negative and extreme rates are refused, never divided', () {
    expect(
      () => convertMinorByInverse(100, 'USD', 'KES', 0),
      throwsA(isA<InvalidRateError>()),
    );
    expect(
      () => convertMinorByInverse(100, 'USD', 'KES', -1),
      throwsA(isA<InvalidRateError>()),
    );
    expect(
      () => convertMinorByInverse(9000000000000000000, 'USD', 'KES', 1),
      throwsArgumentError,
    );
  });
}
