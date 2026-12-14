// Own transfer between currencies (doc 15 §A.6): the rate the person got
// (`transactions.fx_rate_micros`) values what arrived, before any day
// rate, so the exchange gain or loss posts from it. Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/cross_currency_transfers.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

void main() {
  final at = DateTime.utc(2026, 11, 20, 9);
  LedgerEntry side(
    int id,
    String currency,
    int minor,
    TransactionDirection d, {
    int? rate,
    String? rateCurrency,
  }) => LedgerEntry(
    id: id,
    accountId: id,
    occurredAt: at,
    amountMinor: minor,
    direction: d,
    kind: TransactionKind.bank,
    currency: currency,
    gotRateMicros: rate,
    gotRateCurrency: rateCurrency,
  );
  DayRateQuote? none(String from, String to, DateTime at) => null;

  test('the rate got on the money in values it in the money out', () {
    final out = side(1, 'USD', 10000, TransactionDirection.outflow);
    final into = side(
      2,
      'KES',
      1300000,
      TransactionDirection.inflow,
      rate: 128000000,
      rateCurrency: 'USD',
    );
    // KES 13,000.00 at 128 per dollar is USD 101.56: USD 1.56 gained.
    expect(arrivedInOutCurrency(out, into, none), 10156);
  });

  test('the rate got on the money out works the other way', () {
    final out = side(
      1,
      'USD',
      10000,
      TransactionDirection.outflow,
      rate: 7692, // 1 KES bought USD 0.007692
      rateCurrency: 'KES',
    );
    final into = side(2, 'KES', 1300000, TransactionDirection.inflow);
    expect(arrivedInOutCurrency(out, into, none), 10000);
  });

  test('with no rate kept and no day rate, nothing is guessed', () {
    final out = side(1, 'USD', 10000, TransactionDirection.outflow);
    final into = side(2, 'KES', 1300000, TransactionDirection.inflow);
    expect(arrivedInOutCurrency(out, into, none), isNull);
  });
}
