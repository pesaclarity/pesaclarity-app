// Audit C8: findCrossCurrencyTransfers pairs a shilling outflow and a
// dollar inflow at the same bank by themselves when they are within 30
// minutes and 5% of the day's rate. Nothing else ties them; the journal
// then hides the income and spending and books the rate difference as
// Exchange cost. Synthetic data. Each test asserts the CORRECT behaviour.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/cross_currency_transfers.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/own_transfers.dart';

import '../test/domain/fixtures.dart';

const kesAcct = 1;
const usdAcct = 2;

DayRateQuote? rateOn(String from, String to, DateTime at) {
  if (from == to) return const DayRateQuote(1);
  if (from == 'KES' && to == 'USD') return const DayRateQuote(1 / 130);
  if (from == 'USD' && to == 'KES') return const DayRateQuote(130);
  return null;
}

/// KES 13,000 paid from the KCB shilling account to a supplier.
final supplier = LedgerEntry(
  id: 51,
  accountId: kesAcct,
  occurredAt: eat(2026, 11, 14, 10),
  amountMinor: kes(13000),
  direction: TransactionDirection.outflow,
  kind: TransactionKind.bank,
  currency: 'KES',
  counterpartyName: 'SUPPLIER LTD',
);

/// USD 97.00 from a client into the KCB dollar account 20 minutes later.
final client = LedgerEntry(
  id: 52,
  accountId: usdAcct,
  occurredAt: eat(2026, 11, 14, 10, 20),
  amountMinor: 9700,
  direction: TransactionDirection.inflow,
  kind: TransactionKind.bank,
  currency: 'USD',
  counterpartyName: 'CLIENT INC',
);

const accounts = {
  kesAcct: TransferAccount(currency: 'KES', institutionId: 'kcb'),
  usdAcct: TransferAccount(currency: 'USD', institutionId: 'kcb'),
};

void main() {
  test('C8a: two unrelated movements at one bank are not paired by rate and '
      'time alone', () {
    final found = findCrossCurrencyTransfers(
      [supplier, client],
      accounts: accounts,
      rateOn: rateOn,
    );
    printOnFailure('$found');
    expect(found, isEmpty);
  });

  test('C8b: the journal invents no exchange cost from such a pair', () {
    final found = findCrossCurrencyTransfers(
      [supplier, client],
      accounts: accounts,
      rateOn: rateOn,
    );
    final history = applyTransferPairs([
      supplier,
      client,
    ], found.map((t) => t.pair));
    final opened = eat(2026, 11, 1, 0);
    final journal = postJournal(
      accounts: [
        AccountOpening(
          id: kesAcct,
          type: AccountType.bank,
          openingBalanceMinor: kes(50000),
          openingDate: opened,
          openingSource: BalanceSource.userSet,
        ),
        AccountOpening(
          id: usdAcct,
          type: AccountType.bank,
          openingBalanceMinor: 0,
          openingDate: opened,
          currency: 'USD',
          openingSource: BalanceSource.userSet,
        ),
      ],
      history: history,
      categories: const {},
      rateOn: rateOn,
    );
    final cost = journalBalance(
      journal,
      BookAccount.exchangeCost,
      currency: 'KES',
    );
    final spending = journalBalance(
      journal,
      BookAccount.uncategorisedSpending,
      currency: 'KES',
    );
    printOnFailure('exchangeCost=$cost spending=$spending');
    expect(cost, 0, reason: 'exchange cost invented from a guessed pair');
    expect(spending, kes(13000));
  });
}
