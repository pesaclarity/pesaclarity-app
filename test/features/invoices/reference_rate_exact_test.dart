// Phase 1, FX-6: an invoice payment's reference rate comes from the two
// kept rates as exact ratios, rounded once to millionths, not from a float
// division. Synthetic rates.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/domain/documents/invoice_payment.dart';
import 'package:pesaclarity/src/features/invoices/application/invoice_payments.dart';

void main() {
  final at = DateTime.utc(2026, 11, 2);
  final converter = CurrencyConverter(
    base: 'KES',
    rates: ExchangeRates(
      base: 'USD',
      rates: const {'USD': 1, 'KES': 129.25, 'EUR': 0.8, 'GBP': 0.70001},
      fetchedAt: at,
    ),
  );

  test('EUR in GBP: exactly 0.8750125, so 0.875013', () {
    final eur = converter.rateOn('EUR', at)!;
    final gbp = converter.rateOn('GBP', at)!;
    expect(exactReference(eur.exact, gbp.exact)!.micros, 875013);
    // The float division it replaces fell just short: 0.875012.
    expect(FxRate.fromDouble(gbp.rate / eur.rate)!.micros, 875012);
  });

  test('no exact rate: none, and the caller falls back', () {
    expect(exactReference(null, converter.rateOn('GBP', at)!.exact), isNull);
  });
}
