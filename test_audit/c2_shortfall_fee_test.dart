// Audit C2: the difference between the two amounts of a paired own
// transfer is posted as a fee (journal.dart _lostOnTheWay / transferShortfall)
// although no message says any fee was charged. Synthetic data. Each test
// asserts the CORRECT behaviour.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/own_transfers.dart';

import '../test/domain/fixtures.dart';

const kcb = 2;
const mpesa = 1;
final opened = eat(2026, 11, 1, 0);
final accounts = [
  AccountOpening(
    id: mpesa,
    type: AccountType.mpesa,
    openingBalanceMinor: 0,
    openingDate: opened,
    openingSource: BalanceSource.userSet,
  ),
  AccountOpening(
    id: kcb,
    type: AccountType.bank,
    openingBalanceMinor: kes(50000),
    openingDate: opened,
    openingSource: BalanceSource.userSet,
  ),
];

LedgerEntry bankOut(int amount, {int fee = 0}) => LedgerEntry(
  id: 21,
  accountId: kcb,
  occurredAt: eat(2026, 11, 14, 10),
  amountMinor: amount,
  direction: TransactionDirection.outflow,
  kind: TransactionKind.bank,
  feeMinor: fee,
  // The person said it went to M-Pesa.
  transferAccountId: mpesa,
);

LedgerEntry mpesaIn(int amount) => LedgerEntry(
  id: 22,
  accountId: mpesa,
  occurredAt: eat(2026, 11, 14, 13),
  amountMinor: amount,
  direction: TransactionDirection.inflow,
  kind: TransactionKind.received,
  counterpartyName: 'KCB',
);

int feesOf(List<LedgerEntry> history) => journalBalance(
  postJournal(accounts: accounts, history: history, categories: const {}),
  BookAccount.fees,
  currency: 'KES',
);

int unsortedOf(List<LedgerEntry> history) => journalBalance(
  postJournal(accounts: accounts, history: history, categories: const {}),
  BookAccount.notYetSorted,
  currency: 'KES',
);

void main() {
  test('C2a: KES 10,000 left KCB, KES 9,850 reached M-Pesa, no fee printed: '
      'the KES 150 is unexplained, not a fee', () {
    final out = bankOut(kes(10000));
    final into = mpesaIn(kes(9850));
    final pairs = findOwnTransfers([out, into]);
    expect(pairs, [const TransferPair(21, 22)], reason: 'precondition');
    final history = applyTransferPairs([out, into], pairs);
    printOnFailure(
      'fees=${feesOf(history)} notYetSorted=${unsortedOf(history)}',
    );
    expect(feesOf(history), 0, reason: 'difference booked as a fee');
  });

  test('C2b: a printed fee of KES 30 with a KES 30 amount difference is '
      'charged once, not twice', () {
    // transferFit treats "outflow larger by its own fee" as the fee
    // explaining the difference (TransferFit.withFee).
    final out = bankOut(kes(5030), fee: kes(30));
    final into = mpesaIn(kes(5000));
    final pairs = findOwnTransfers([out, into]);
    expect(pairs, [const TransferPair(21, 22)], reason: 'precondition');
    expect(transferFit(out, into), TransferFit.withFee);
    final history = applyTransferPairs([out, into], pairs);
    printOnFailure('fees=${feesOf(history)}');
    // Either the KES 30 is the printed fee (fees 30, wallet -5,030) or the
    // amounts already exclude it (then pairing used the fee to explain a
    // difference it does not explain). The journal charges both.
    expect(feesOf(history), kes(30));
  });
}
