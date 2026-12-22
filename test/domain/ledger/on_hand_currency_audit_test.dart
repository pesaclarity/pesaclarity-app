// E3: OnHand.at added every day-to-day account's balance in its own minor
// units, whatever its currency. Home's On hand (onHandProvider), Safe to
// spend's cap (_onHand) and Until next money all use it. Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/exchange_rates.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/on_hand.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../helpers/journal_reads.dart';
import '../fixtures.dart';

void main() {
  test('a USD day-to-day account is not added to On hand as shillings', () {
    final opened = eat(2026, 11, 1, 0);
    final mpesa = AccountOpening(
      id: 1,
      type: AccountType.mpesa,
      openingBalanceMinor: kes(5000),
      openingDate: opened,
      openingSource: BalanceSource.userSet,
    );
    // A dollar bank account holding USD 1,000.00 (100,000 cents).
    final usd = AccountOpening(
      id: 2,
      type: AccountType.bank,
      openingBalanceMinor: 100000,
      openingDate: opened,
      currency: 'USD',
      openingSource: BalanceSource.userSet,
    );
    final accounts = [mpesa, usd];
    final onHand = OnHand.at(
      accounts,
      const [],
      balances: journalOf(accounts, const []),
      today: CalendarDate(2026, 11, 20),
      rainyDayMinor: 0,
    );
    // Correct: either USD is converted at a dated rate (~KES 129,000) or it
    // is left out/flagged. Never KES 5,000 + 1,000 "shillings" = 6,000.
    expect(
      onHand.totalMinor,
      isNot(kes(6000)),
      reason:
          'USD cents were summed as KES cents: '
          '${onHand.totalMinor / 100} KES',
    );
  });

  final opened = eat(2026, 11, 1, 0);
  final mpesa = AccountOpening(
    id: 1,
    type: AccountType.mpesa,
    openingBalanceMinor: kes(5000),
    openingDate: opened,
    openingSource: BalanceSource.userSet,
  );
  final usd = AccountOpening(
    id: 2,
    type: AccountType.bank,
    openingBalanceMinor: 100000,
    openingDate: opened,
    currency: 'USD',
    openingSource: BalanceSource.userSet,
  );
  OnHand onHandOf({CurrencyConverter? converter, int notOwn = 0}) => OnHand.at(
    [mpesa, usd],
    const [],
    balances: journalOf([mpesa, usd], const []),
    today: CalendarDate(2026, 11, 20),
    rainyDayMinor: 0,
    converter: converter,
    notOwnMinor: notOwn,
  );

  test('with no rate the dollars are left out, and named', () {
    final onHand = onHandOf();
    expect(onHand.totalMinor, kes(5000));
    expect(onHand.leftOutAccountIds, {2});
    expect(onHand.known, isTrue);
  });

  test('with a rate the dollars count at the day\'s rate', () {
    final onHand = onHandOf(
      converter: const CurrencyConverter(
        base: 'KES',
        ownRates: {'USD': 1 / 129},
      ),
    );
    expect(onHand.byAccount[2], kes(129000));
    expect(onHand.totalMinor, kes(134000));
    expect(onHand.leftOutAccountIds, isEmpty);
  });

  test('money held for another space is in On hand, not spendable', () {
    final onHand = onHandOf(notOwn: kes(1500));
    expect(onHand.totalMinor, kes(5000));
    expect(onHand.spendableMinor, kes(3500));
  });
}
