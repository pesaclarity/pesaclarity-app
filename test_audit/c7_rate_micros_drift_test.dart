// Audit C7: the rate the person got is kept as integer micros
// (transactions.fx_rate_micros = (rate * 1e6).round()) in the direction
// "one account-currency unit bought this much of the payment's currency"
// (message_twins_store.dart, rateGotFrom, setRateGot). For KES->USD that
// is ~0.0077, kept to 4 significant digits, so converting the payment back
// does not give what the bank took. Synthetic data. Each test asserts the
// CORRECT behaviour.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/cross_currency_transfers.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

void main() {
  test('C7a: a USD 1,000.00 card payment that took KES 130,000.00 moves the '
      'KES account by exactly KES 130,000.00', () {
    const cardMinor = 100000; // USD 1,000.00
    const accountMinor = 13000000; // KES 130,000.00
    // message_twins_store.dart:416 and :430 (both 2-decimal currencies).
    const rate = cardMinor / accountMinor * 1.0;
    final micros = (rate * 1e6).round();
    expect(micros, 7692);
    // As read back (transactions_repository.dart:1274, 1292).
    const converter = CurrencyConverter(base: 'KES');
    final back = converter.convertTo(
      cardMinor,
      'USD',
      'KES',
      DateTime.utc(2026, 11, 20),
      gotCurrency: 'KES',
      gotRate: micros / 1e6,
    );
    printOnFailure('back=${back?.minor}');
    expect(back?.minor, accountMinor, reason: 'drift from 6-decimal rate');
  });

  test('C7b: USD 100,000.00 changed into exactly KES 13,000,000.00 at a '
      'kept rate posts no phantom exchange cost', () {
    final at = DateTime.utc(2026, 11, 20, 9);
    // Rate kept on the dollar side the way the column holds it: one KES
    // bought r/1e6 USD (as test/domain/ledger/transfer_fx_test.dart).
    final out = LedgerEntry(
      id: 1,
      accountId: 1,
      occurredAt: at,
      amountMinor: 10000000, // USD 100,000.00
      direction: TransactionDirection.outflow,
      kind: TransactionKind.bank,
      currency: 'USD',
      gotRateMicros: (1 / 130 * 1e6).round(), // 7692
      gotRateCurrency: 'KES',
    );
    final into = LedgerEntry(
      id: 2,
      accountId: 2,
      occurredAt: at,
      amountMinor: 1300000000, // KES 13,000,000.00
      direction: TransactionDirection.inflow,
      kind: TransactionKind.bank,
      currency: 'KES',
    );
    final arrived = arrivedInOutCurrency(out, into, (from, to, at) => null);
    printOnFailure('arrived=$arrived cost=${10000000 - (arrived ?? 0)}');
    // Journal: Exchange cost = out - arrived (journal.dart:169). At 130.00
    // per dollar exactly, nothing was lost.
    expect(arrived, 10000000);
  });
}
