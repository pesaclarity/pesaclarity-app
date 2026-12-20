// Audit B2 (P0.7): a typed opening is never replaced by the first reported balance.
// Audit B: journal posting, opening balances and reconciliation (domain).
// Synthetic data only. Each test asserts the CORRECT behaviour, so a
// failure proves a defect.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/journal.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';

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
  group('B2 typed opening balance', () {
    test('a typed (userSet) opening is not silently replaced by the first '
        'reported balance; the difference is an open item', () {
      final account = AccountOpening(
        id: bank,
        type: AccountType.bank,
        openingBalanceMinor: kes(10000),
        openingDate: eat(2026, 11, 1, 0),
        openingSource: BalanceSource.userSet,
      );
      // One payment of 1,000; the bank then says 12,000. From the typed
      // 10,000 the records say 9,000: KES 3,000 is unexplained.
      final history = [tx(1, eat(2026, 11, 5), kes(1000), balance: kes(12000))];
      final journal = postJournal(
        accounts: [account],
        history: history,
        categories: const {},
      );
      final opening = journal.singleWhere(
        (e) => e.source == JournalSource.opening,
      );
      final openingMoney = opening.lines
          .singleWhere((l) => l.account == const BookAccount.money(bank))
          .amountMinor;
      expect(
        openingMoney,
        kes(10000),
        reason: 'the person typed 10,000; journal posted $openingMoney',
      );
      expect(
        sumOn(
          journal,
          BookAccount.notYetSorted,
          source: JournalSource.balanceDifference,
        ),
        -kes(3000),
        reason:
            'KES 3,000 between the typed opening and the bank is unexplained',
      );
      final check = checkAccount(account, history);
      expect(
        check.gaps,
        isNotEmpty,
        reason:
            'the balance check never compares the opening to the first '
            'reported balance',
      );
    });
  });
}
