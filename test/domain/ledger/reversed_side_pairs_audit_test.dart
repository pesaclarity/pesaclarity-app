// Audit C10: a same-currency payment to an own account that M-Pesa
// reversed can still be paired with a later, unrelated credit on that
// account (findOwnTransfers never excludes reversed entries; only the
// cross-currency rule does). The journal then leaves money in transit and
// hides the credit. Synthetic data. Each test asserts the CORRECT
// behaviour.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/own_transfers.dart';

import '../fixtures.dart';

const mpesa = 1;
const kcb = 2;
final opened = eat(2026, 11, 1, 0);

void main() {
  // As pairOwnTransfers reads rows (transactions_repository.dart:812-820),
  // reversedPair is not set; the reversal names the payment's code.
  LedgerEntry paidAs({bool reversed = false}) => LedgerEntry(
    id: 61,
    accountId: mpesa,
    occurredAt: eat(2026, 11, 10, 9),
    amountMinor: kes(10000),
    direction: TransactionDirection.outflow,
    kind: TransactionKind.paybill,
    transferAccountId: kcb,
    counterpartyKind: PayeeIdentifierKind.paybill,
    counterpartyValue: '522522#1234567890',
    reversedPair: reversed,
  );
  final paid = paidAs();
  LedgerEntry reversalAs({bool reversed = false}) => LedgerEntry(
    id: 62,
    accountId: mpesa,
    occurredAt: eat(2026, 11, 10, 10),
    amountMinor: kes(10000),
    direction: TransactionDirection.inflow,
    kind: TransactionKind.reversal,
    reversedPair: reversed,
  );
  final reversal = reversalAs();
  // Two days later a customer pays KES 10,000 into KCB.
  final customer = LedgerEntry(
    id: 63,
    accountId: kcb,
    occurredAt: eat(2026, 11, 12, 9),
    amountMinor: kes(10000),
    direction: TransactionDirection.inflow,
    kind: TransactionKind.bank,
    counterpartyName: 'ACME TRADERS LTD',
  );

  test('C10a: a reversed payment is not paired with a later credit', () {
    final pairs = findOwnTransfers([paid, reversal, customer]);
    expect(pairs, isEmpty);
  });

  test('C10b: the journal keeps the credit as money in and transit at 0', () {
    final pairs = findOwnTransfers([paid, reversal, customer]);
    // The app's ledger read marks the payment and its reversal.
    final history = applyTransferPairs([
      paidAs(reversed: true),
      reversalAs(reversed: true),
      customer,
    ], pairs);
    final journal = postJournal(
      accounts: [
        AccountOpening(
          id: mpesa,
          type: AccountType.mpesa,
          openingBalanceMinor: kes(20000),
          openingDate: opened,
          openingSource: BalanceSource.userSet,
        ),
        AccountOpening(
          id: kcb,
          type: AccountType.bank,
          openingBalanceMinor: 0,
          openingDate: opened,
          openingSource: BalanceSource.userSet,
        ),
      ],
      history: history,
      categories: const {},
    );
    int bal(BookAccount x) => journalBalance(journal, x, currency: 'KES');
    printOnFailure(
      'pairs=$pairs transit=${bal(BookAccount.moneyInTransit)} '
      'income=${bal(BookAccount.uncategorisedIncome)}',
    );
    expect(bal(BookAccount.moneyInTransit), 0);
    // Owner's decision (26 December 2026, D15): money in nobody filed waits in
    // Not yet sorted in every space
    // (Uncategorised income before).
    expect(bal(BookAccount.notYetSorted), kes(10000));
  });
}
