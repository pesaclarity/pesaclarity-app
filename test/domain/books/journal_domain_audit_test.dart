// Audit B: journal posting, opening balances and reconciliation (domain).
// Synthetic data only. Each test asserts the CORRECT behaviour, so a
// failure proves a defect.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/journal.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/own_transfers.dart';

import '../fixtures.dart';

const bank = 1;
const mpesa = 2;

LedgerEntry tx(
  int id,
  DateTime at,
  int amount, {
  int account = bank,
  bool inflow = false,
  TransactionKind kind = TransactionKind.till,
  int fee = 0,
  int? balance,
  int? pair,
  CategoryType? type,
  TransactionSource source = TransactionSource.sms,
}) => LedgerEntry(
  id: id,
  accountId: account,
  occurredAt: at,
  amountMinor: amount,
  direction: inflow
      ? TransactionDirection.inflow
      : TransactionDirection.outflow,
  kind: kind,
  feeMinor: fee,
  balanceAfterMinor: balance,
  transferPairId: pair,
  categoryType: type,
  source: source,
);

int sumOn(List<JournalEntry> entries, BookAccount a, {JournalSource? source}) {
  var s = 0;
  for (final e in entries) {
    if (source != null && e.source != source) continue;
    for (final l in e.lines) {
      if (l.account == a) s += l.amountMinor;
    }
  }
  return s;
}

void main() {
  group('B6 transfer difference becomes a fee', () {
    test('a confirmed transfer whose amounts differ (no fee '
        'printed) does not invent a fee', () {
      final accounts = [
        AccountOpening(
          id: bank,
          type: AccountType.bank,
          openingBalanceMinor: kes(50000),
          openingDate: eat(2026, 11, 1, 0),
        ),
        AccountOpening(
          id: mpesa,
          type: AccountType.mpesa,
          openingBalanceMinor: 0,
          openingDate: eat(2026, 11, 1, 0),
        ),
      ];
      // 20,400 leaves the bank; 20,000 arrives on M-Pesa two minutes later.
      // Neither message prints a fee. Amount and time alone no longer pair
      // them (C1): they pair once the person says Yes, as below.
      final out = tx(
        1,
        eat(2026, 11, 14, 10),
        kes(20400),
        kind: TransactionKind.bank,
      );
      final into = tx(
        2,
        eat(2026, 11, 14, 10, 2),
        kes(20000),
        account: mpesa,
        inflow: true,
        kind: TransactionKind.received,
      );
      final pairs = findOwnTransfers([out, into]);
      // C1 (owner-approved schema plan, 23 Dec 2026): this precondition
      // encoded the amount-and-time guess C1 removes; the pair below is the
      // person's Yes.
      expect(pairs, isEmpty, reason: 'a guess is only a suggestion');
      final history = [
        out.copyWith(transferPairId: 2),
        into.copyWith(transferPairId: 1),
      ];
      final journal = postJournal(
        accounts: accounts,
        history: history,
        categories: const {},
      );
      expect(
        sumOn(journal, BookAccount.fees),
        0,
        reason:
            'no fee was printed; KES 400 should be an unexplained '
            'difference needing confirmation, not a fee',
      );
    });
  });

  group('invariants (should hold)', () {
    test('every postJournal entry balances; (source, sourceId) is unique', () {
      final accounts = [
        AccountOpening(
          id: bank,
          type: AccountType.bank,
          openingBalanceMinor: kes(50000),
          openingDate: eat(2026, 11, 1, 0),
        ),
        AccountOpening(
          id: mpesa,
          type: AccountType.mpesa,
          openingBalanceMinor: kes(1000),
          openingDate: eat(2026, 11, 1, 0),
        ),
      ];
      final history = [
        tx(1, eat(2026, 11, 2), kes(500), account: mpesa, balance: kes(500)),
        tx(2, eat(2026, 11, 3), kes(3000), kind: TransactionKind.bank, pair: 3),
        tx(
          3,
          eat(2026, 11, 3, 12, 1),
          kes(2950),
          account: mpesa,
          inflow: true,
          kind: TransactionKind.received,
          pair: 2,
        ),
        tx(4, eat(2026, 11, 4), kes(10000), account: mpesa, balance: kes(1)),
      ];
      final journal = postJournal(
        accounts: accounts,
        history: history,
        categories: const {},
      );
      for (final e in journal) {
        expect(e.isBalanced, isTrue, reason: '$e');
      }
      final keys = [for (final e in journal) (e.source, e.sourceId)];
      expect(keys.toSet().length, keys.length);
    });
  });
}
