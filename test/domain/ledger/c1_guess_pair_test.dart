// Audit C1: a pair guessed from amount and time alone becomes an own
// transfer (posted through Money in transit, with the difference as a fee)
// before the person answers "Was this a move between your accounts?".
// Synthetic data. Each test asserts the CORRECT behaviour.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/ledger/own_accounts.dart';
import 'package:pesaclarity/src/domain/ledger/own_transfers.dart';

import '../fixtures.dart';

const mpesa = 1;
const kcb = 2;

final opened = eat(2026, 11, 1, 0);
final accounts = [
  AccountOpening(
    id: mpesa,
    type: AccountType.mpesa,
    openingBalanceMinor: kes(10000),
    openingDate: opened,
    openingSource: BalanceSource.userSet,
  ),
  AccountOpening(
    id: kcb,
    type: AccountType.bank,
    openingBalanceMinor: kes(0),
    openingDate: opened,
    openingSource: BalanceSource.userSet,
  ),
];

final own = OwnAccounts(const [
  OwnAccount(id: mpesa, reference: '0700000000', institutionId: 'mpesa'),
  OwnAccount(id: kcb, reference: '1234567890', institutionId: 'kcb'),
]);

/// KES 5,000 sent on M-Pesa to a friend (her number printed).
LedgerEntry sentToFriend({int amount = 500000}) => LedgerEntry(
  id: 11,
  accountId: mpesa,
  occurredAt: eat(2026, 11, 14, 10),
  amountMinor: amount,
  direction: TransactionDirection.outflow,
  kind: TransactionKind.sent,
  counterpartyName: 'JANE WANJIKU',
  counterpartyKind: PayeeIdentifierKind.phone,
  counterpartyValue: '0711000001',
);

/// A customer pays into KCB 15 minutes later; the bank names only the
/// payer, no number.
LedgerEntry customerPaysBank({int amount = 495000}) => LedgerEntry(
  id: 12,
  accountId: kcb,
  occurredAt: eat(2026, 11, 14, 10, 15),
  amountMinor: amount,
  direction: TransactionDirection.inflow,
  kind: TransactionKind.bank,
  counterpartyName: 'ACME TRADERS LTD',
);

void main() {
  test('C1a: an unrelated send and bank credit of KES 4,950 must not be '
      'paired before the person confirms', () {
    final out = sentToFriend();
    final into = customerPaysBank();
    final pairs = findOwnTransfers([out, into], own: own);
    // Correct: nothing ties them but amount and time; at most a question.
    expect(
      pairs,
      isEmpty,
      reason:
          'paired as an own transfer from amount (within KES 100) and time '
          '(within 30 min) alone',
    );
  });

  test('C1b: equal-amount unrelated transactions are not an own transfer', () {
    final out = sentToFriend(amount: kes(2000));
    final into = customerPaysBank(amount: kes(2000));
    final pairs = findOwnTransfers([out, into], own: own);
    expect(pairs, isEmpty);
  });

  test('C1c: a guessed pair must not erase spending/income nor invent a fee '
      'in the journal', () {
    final out = sentToFriend();
    final into = customerPaysBank();
    final pairs = findOwnTransfers([out, into], own: own);
    final history = applyTransferPairs([out, into], pairs);
    // What the app holds while the question is unanswered.
    final paired = history.every((e) => e.transferPairId != null);
    final certainty = paired
        ? moveCertainty(history[0], history[1], own: own)
        : null;
    final journal = postJournal(
      accounts: accounts,
      history: history,
      categories: const {},
    );
    int bal(BookAccount a) => journalBalance(journal, a, currency: 'KES');
    printOnFailure(
      'paired=$paired certainty=$certainty roles='
      '${history.map(roleOf).toList()} fees=${bal(BookAccount.fees)} '
      'spending=${bal(BookAccount.uncategorisedSpending)} '
      'income=${bal(BookAccount.uncategorisedIncome)} '
      'transit=${bal(BookAccount.moneyInTransit)}',
    );
    // Correct: KES 5,000 is spending (or awaiting a payee) and KES 4,950
    // money in; no fee was charged by anyone.
    expect(bal(BookAccount.fees), 0, reason: 'KES 50 fee invented');
    expect(bal(BookAccount.uncategorisedSpending), kes(5000));
    // Owner's decision (26 December 2026, D15): money in nobody filed waits in
    // Not yet sorted in every space
    // (Uncategorised income before).
    expect(bal(BookAccount.notYetSorted), kes(4950));
  });
}
