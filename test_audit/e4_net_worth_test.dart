// E4 (prior PF-06, PF-07): net worth counts an unknown opening as 0 and
// drops accounts in another currency, without saying it is incomplete.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/goals/net_worth.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';

import '../test/domain/fixtures.dart';
import '../test/helpers/journal_reads.dart';

void main() {
  final opened = eat(2026, 10, 1, 0);
  final now = eat(2026, 11, 20);

  test('a bank with an unknown opening does not lower net worth by its '
      'spending (PF-06)', () {
    final mpesa = AccountOpening(
      id: 1,
      type: AccountType.mpesa,
      openingBalanceMinor: kes(10000),
      openingDate: opened,
      openingSource: BalanceSource.userSet,
    );
    // Bank: messages carry no balance and nobody set one.
    final bank = AccountOpening(
      id: 2,
      type: AccountType.bank,
      openingBalanceMinor: 0,
      openingDate: opened,
      openingSource: BalanceSource.unknown,
    );
    final entries = [
      entry(at: eat(2026, 10, 5), amount: kes(30000), accountId: 2),
    ];
    final accounts = [mpesa, bank];
    final nw = NetWorth.at(
      now: now,
      accounts: accounts,
      balances: journalOf(accounts, entries),
      debtsOwedMinor: 0,
      debtsRepaidThisMonthMinor: 0,
      debtsTakenThisMonthMinor: 0,
      lentOutstandingMinor: 0,
      lentOutstandingAtMonthStartMinor: 0,
    );
    // NetWorth has no "incomplete" flag; the bank's -30,000 is counted.
    expect(
      nw.valueMinor,
      isNot(kes(10000 - 30000)),
      reason:
          'net worth shows ${nw.valueMinor / 100}: the unknown bank '
          'reads as 30,000 below zero',
    );
  });

  test('a USD savings account is not silently dropped (PF-07)', () {
    final mpesa = AccountOpening(
      id: 1,
      type: AccountType.mpesa,
      openingBalanceMinor: kes(10000),
      openingDate: opened,
      openingSource: BalanceSource.userSet,
    );
    final usd = AccountOpening(
      id: 2,
      type: AccountType.moneyMarket,
      openingBalanceMinor: 500000, // USD 5,000.00
      openingDate: opened,
      currency: 'USD',
      openingSource: BalanceSource.userSet,
    );
    final accounts = [mpesa, usd];
    final nw = NetWorth.at(
      now: now,
      accounts: accounts,
      balances: journalOf(accounts, const []),
      debtsOwedMinor: 0,
      debtsRepaidThisMonthMinor: 0,
      debtsTakenThisMonthMinor: 0,
      lentOutstandingMinor: 0,
      lentOutstandingAtMonthStartMinor: 0,
    );
    expect(
      nw.valueMinor,
      greaterThan(kes(10000)),
      reason: 'USD 5,000 contributes nothing: ${nw.valueMinor / 100}',
    );
  });
}
