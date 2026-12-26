// Audit C property harness: random sequences of own transfers that are
// proven by one transaction code on both sides, mixed with unrelated
// spending and money in. Expected position is computed independently of
// the app: own transfers never create income or spending, fees are exactly
// the fees printed, transit clears. A second property counts how often
// unrelated movements are paired by amount/time alone (C1). Synthetic data.
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/own_transfers.dart';

const a = 1;
const b = 2;
final opened = DateTime.utc(2026);
final accounts = [
  for (final id in [a, b])
    AccountOpening(
      id: id,
      type: id == a ? AccountType.mpesa : AccountType.bank,
      openingBalanceMinor: 100000000,
      openingDate: opened,
      openingSource: BalanceSource.userSet,
    ),
];

void main() {
  test('coded own transfers: no income, no spending, fees as printed, '
      'transit zero (200 random runs)', () {
    for (var seed = 0; seed < 200; seed++) {
      final r = Random(seed);
      final entries = <LedgerEntry>[];
      final receipts = <int, String?>{};
      var id = 1;
      var t = opened.add(const Duration(days: 1));
      var printedFees = 0;
      var spending = 0;
      var moneyIn = 0;
      for (var i = 0; i < 20; i++) {
        t = t.add(Duration(hours: 2 + r.nextInt(48)));
        final amount = (1 + r.nextInt(5000)) * 100;
        switch (r.nextInt(3)) {
          case 0: // own transfer, same code both sides
            final fee = r.nextBool() ? (r.nextInt(100) + 1) * 100 : 0;
            final fromA = r.nextBool();
            final code = 'TX${seed}N$i'.padRight(10, 'Z');
            final outId = id++;
            final inId = id++;
            entries
              ..add(
                LedgerEntry(
                  id: outId,
                  accountId: fromA ? a : b,
                  occurredAt: t,
                  amountMinor: amount,
                  direction: TransactionDirection.outflow,
                  kind: TransactionKind.bank,
                  feeMinor: fee,
                ),
              )
              ..add(
                LedgerEntry(
                  id: inId,
                  accountId: fromA ? b : a,
                  occurredAt: t.add(Duration(minutes: r.nextInt(120))),
                  amountMinor: amount,
                  direction: TransactionDirection.inflow,
                  kind: TransactionKind.bank,
                ),
              );
            receipts[outId] = code;
            receipts[inId] = code;
            printedFees += fee;
          case 1: // till payment (spending)
            entries.add(
              LedgerEntry(
                id: id++,
                accountId: a,
                occurredAt: t,
                amountMinor: amount,
                direction: TransactionDirection.outflow,
                kind: TransactionKind.till,
              ),
            );
            spending += amount;
          default: // money in, far from anything else
            entries.add(
              LedgerEntry(
                id: id++,
                accountId: b,
                occurredAt: t.add(const Duration(hours: 1)),
                amountMinor: amount + 7, // never equal to a transfer
                direction: TransactionDirection.inflow,
                kind: TransactionKind.bank,
              ),
            );
            moneyIn += amount + 7;
        }
      }
      final pairs = findOwnTransfers(entries, receipts: receipts);
      final history = applyTransferPairs(entries, pairs);
      final journal = postJournal(
        accounts: accounts,
        history: history,
        categories: const {},
      );
      int bal(BookAccount x) => journalBalance(journal, x, currency: 'KES');
      expect(bal(BookAccount.fees), printedFees, reason: 'seed $seed');
      expect(
        bal(BookAccount.uncategorisedSpending),
        spending,
        reason: 'seed $seed',
      );
      // Owner's decision (26 December 2026, D15): money in nobody filed waits
      // in Not yet sorted in every space
      // (Uncategorised income before).
      // No gap besides it: Not yet sorted holds exactly that money in.
      expect(bal(BookAccount.notYetSorted), moneyIn, reason: 'seed $seed');
      expect(bal(BookAccount.moneyInTransit), 0, reason: 'seed $seed');
    }
  });

  test('C1 property: unrelated movements within 30 min and KES 100 never '
      'pair (500 random draws)', () {
    var wrong = 0;
    for (var seed = 0; seed < 500; seed++) {
      final r = Random(seed);
      final amount = (100 + r.nextInt(20000)) * 100;
      final diff = r.nextInt(101) * 100; // 0..KES 100
      final out = LedgerEntry(
        id: 1,
        accountId: a,
        occurredAt: opened,
        amountMinor: amount,
        direction: TransactionDirection.outflow,
        kind: TransactionKind.sent,
        counterpartyName: 'SOMEONE ELSE',
      );
      final into = LedgerEntry(
        id: 2,
        accountId: b,
        occurredAt: opened.add(Duration(minutes: r.nextInt(31))),
        amountMinor: amount - diff,
        direction: TransactionDirection.inflow,
        kind: TransactionKind.bank,
        counterpartyName: 'A CUSTOMER',
      );
      if (findOwnTransfers([out, into]).isNotEmpty) wrong++;
    }
    expect(wrong, 0, reason: '$wrong of 500 unrelated pairs became transfers');
  });
}
