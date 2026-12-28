// Phase 1, FX-2: the converter works on the rates as the rate store keeps
// them, exact ratios, never through a float division. Synthetic rates.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exact_rate.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';

void main() {
  // Fetched against USD, as a rates service gives them.
  final rates = ExchangeRates(
    base: 'USD',
    rates: const {'USD': 1, 'KES': 129.25, 'EUR': 0.8},
    fetchedAt: DateTime.utc(2026, 11, 2),
  );
  final converter = CurrencyConverter(base: 'KES', rates: rates);

  test('a cross rate converts exactly: EUR 1,000.08 is KES 161,575.43', () {
    // 1,000.08 × 129.25 ÷ 0.8 = 161,575.425 exactly, which rounds up. Through
    // a float division of the two rates it came to 161,575.42.
    expect(
      converter.convert(100008, 'EUR', DateTime.utc(2026, 11, 2))!.baseMinor,
      16157543,
    );
    expect(converter.toBase(100008, 'EUR'), 16157543);
  });

  test('the cross rate itself is the exact ratio of the two kept', () {
    expect(rates.exactRate('KES', 'EUR'), const ExactRate(16, 2585));
    expect(rates.exactRate('USD', 'KES'), const ExactRate(517, 4));
  });

  test('an own rate converts at the ratio the store keeps', () {
    // One KES buys 0.0077 USD: USD 1,000.00 is KES 129,870.13 (129,870.1298…).
    const own = CurrencyConverter(base: 'KES', ownRates: {'USD': 0.0077});
    expect(
      own.convert(100000, 'USD', DateTime.utc(2026, 11, 2))!.baseMinor,
      12987013,
    );
    expect(own.fromBase(12987013, 'USD'), 100000);
  });

  test('back out of the base: KES 161,575.43 is EUR 1,000.08', () {
    expect(converter.fromBase(16157543, 'EUR'), 100008);
  });

  test('the 64-bit path rounds as BigInt does, either side of its limit', () {
    final random = Random(7);
    int reference(int minor, ExactRate r) => ExactRate.roundRatio(
      BigInt.from(minor) * BigInt.from(r.numerator) * BigInt.from(100),
      BigInt.from(r.denominator) * BigInt.from(100),
    );
    for (var i = 0; i < 5000; i++) {
      final minor = (random.nextDouble() * pow(10, random.nextInt(15))).round();
      final rate = ExactRate(
        1 + random.nextInt(1 << 30) * (1 + random.nextInt(1 << 20)),
        pow(10, random.nextInt(18)).toInt(),
      );
      for (final m in [minor, -minor]) {
        expect(
          convertMinorExact(m, from: 'USD', to: 'KES', rate: rate),
          reference(m, rate),
          reason: '$m at $rate',
        );
      }
    }
  });
}
