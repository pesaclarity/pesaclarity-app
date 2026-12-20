// E3: OnHand.at adds every day-to-day account's balance in its own minor
// units, whatever its currency. Home's On hand (onHandProvider), Safe to
// spend's cap (_onHand) and Until next money all use it. Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/on_hand.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/journal_reads.dart';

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
}
