// Audit C4: money in transit (an own transfer whose other side has not
// arrived) is counted as available on the bank by Balances / On hand, but
// left out of net worth entirely. Net position and available funds are
// swapped. Synthetic data. Each test asserts the CORRECT behaviour.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/goals/net_worth.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/on_hand.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../test/domain/fixtures.dart';

const mpesa = 1;
const kcb = 2;
final opened = eat(2026, 11, 1, 0);

final mp = AccountOpening(
  id: mpesa,
  type: AccountType.mpesa,
  openingBalanceMinor: kes(20000),
  openingDate: opened,
  openingSource: BalanceSource.userSet,
);
final bank = AccountOpening(
  id: kcb,
  type: AccountType.bank,
  openingBalanceMinor: kes(1000),
  openingDate: opened,
  openingSource: BalanceSource.userSet,
);

final sent = LedgerEntry(
  id: 41,
  accountId: mpesa,
  occurredAt: eat(2026, 12, 19, 9),
  amountMinor: kes(10000),
  direction: TransactionDirection.outflow,
  kind: TransactionKind.paybill,
  balanceAfterMinor: kes(10000),
  transferAccountId: kcb,
  counterpartyKind: PayeeIdentifierKind.paybill,
  counterpartyValue: '522522#1234567890',
);

void main() {
  test('C4: net worth and On hand agree on where KES 10,000 in transit is',
      () {
    final all = [sent];
    final balances = JournalBalances.ofRecords([mp, bank], all);
    final journal = postJournal(
      accounts: [mp, bank],
      history: all,
      categories: const {},
    );
    final transit = journalBalance(
      journal,
      BookAccount.moneyInTransit,
      currency: 'KES',
    );
    final now = eat(2026, 12, 20);
    final worth = NetWorth.at(
      now: now,
      accounts: [mp, bank],
      balances: balances,
      debtsOwedMinor: 0,
      debtsRepaidThisMonthMinor: 0,
      debtsTakenThisMonthMinor: 0,
      lentOutstandingMinor: 0,
      lentOutstandingAtMonthStartMinor: 0,
    );
    final onHand = OnHand.at(
      [mp, bank],
      all,
      balances: balances,
      today: CalendarDate(2026, 12, 20),
      rainyDayMinor: 0,
    );
    printOnFailure(
      'transit=$transit netWorth=${worth.valueMinor} '
      'onHand=${onHand.accountsMinor} byAccount=${onHand.byAccount}',
    );
    // Net position: 10,000 M-Pesa + 1,000 KCB + 10,000 in transit.
    expect(worth.valueMinor, kes(21000), reason: 'transit dropped');
    // Available: only what the accounts confirm.
    expect(onHand.accountsMinor, kes(11000), reason: 'transit available');
    // And net worth did not "fall" this month by a move between accounts.
    expect(worth.changeThisMonthMinor, 0);
  });
}
