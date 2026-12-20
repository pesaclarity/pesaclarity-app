// Audit C3: money sent to an own bank account whose bank side has not
// arrived (waitingForBank) is added to the bank's displayed balance and to
// On hand, with no expiry and even after M-Pesa reversed the payment.
// Synthetic data. Each test asserts the CORRECT behaviour.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/bank_balances.dart';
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

/// A KCB account whose messages carry no balance; the person set
/// KES 1,000 when they added it.
final bank = AccountOpening(
  id: kcb,
  type: AccountType.bank,
  openingBalanceMinor: kes(1000),
  openingDate: opened,
  openingSource: BalanceSource.userSet,
);

/// M-Pesa paid KES 10,000 to KCB's paybill for the person's own account
/// (markTransferToOwnAccount set transferAccountId from the number).
LedgerEntry paybillToOwnBank({bool reversed = false}) => LedgerEntry(
  id: 31,
  accountId: mpesa,
  occurredAt: eat(2026, 11, 10, 9),
  amountMinor: kes(10000),
  direction: TransactionDirection.outflow,
  kind: TransactionKind.paybill,
  balanceAfterMinor: kes(10000),
  transferAccountId: kcb,
  counterpartyKind: PayeeIdentifierKind.paybill,
  counterpartyValue: '522522#1234567890',
  reversedPair: reversed,
);

/// M-Pesa reversed it the same day: the money came back.
LedgerEntry reversal() => LedgerEntry(
  id: 32,
  accountId: mpesa,
  occurredAt: eat(2026, 11, 10, 11),
  amountMinor: kes(10000),
  direction: TransactionDirection.inflow,
  kind: TransactionKind.reversal,
  balanceAfterMinor: kes(20000),
  reversedPair: true,
);

void main() {
  test('C3a: a payment M-Pesa reversed is not waiting for the bank', () {
    final all = [paybillToOwnBank(reversed: true), reversal()];
    // M-Pesa is back to 20,000; KCB never received anything: 1,000.
    expect(
      waitingForBankMinor(bank, all),
      0,
      reason: 'the reversed payment still counts on the bank',
    );
  });

  test('C3b: the KES 10,000 is not counted twice in On hand after the '
      'reversal', () {
    final all = [paybillToOwnBank(reversed: true), reversal()];
    final onHand = OnHand.at(
      [mp, bank],
      all,
      balances: JournalBalances.ofRecords([mp, bank], all),
      today: CalendarDate(2026, 12, 20),
      rainyDayMinor: 0,
    );
    printOnFailure('byAccount=${onHand.byAccount}');
    // Truth: 20,000 on M-Pesa + 1,000 at KCB.
    expect(onHand.accountsMinor, kes(21000));
  });

  test('C3c: money still in transit is not available to spend at the bank',
      () {
    // Not reversed, bank side simply not read yet (40 days later still).
    final all = [paybillToOwnBank()];
    final onHand = OnHand.at(
      [mp, bank],
      all,
      balances: JournalBalances.ofRecords([mp, bank], all),
      today: CalendarDate(2026, 12, 20),
      rainyDayMinor: 0,
    );
    printOnFailure('byAccount=${onHand.byAccount}');
    // Available: 10,000 on M-Pesa + 1,000 confirmed at KCB. The 10,000
    // in transit is the person's (net position) but not available funds
    // until the bank confirms it, and after 40 days it needs a question.
    expect(onHand.byAccount[kcb], kes(1000));
  });
}
