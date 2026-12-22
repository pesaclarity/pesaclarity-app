// B3 (audit 19): rounding the balance check lets through adds up, as the books keep it. Moved from test_audit.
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
  group('B3 tolerance: balance check vs journal', () {
    test('a gap the journal posts to Not yet sorted is also shown by the '
        'balance check (and vice versa)', () {
      final account = AccountOpening(
        id: mpesa,
        type: AccountType.mpesa,
        openingBalanceMinor: 0,
        openingDate: eat(2026, 11, 1, 0),
      );
      final history = [
        tx(
          1,
          eat(2026, 11, 10, 9),
          kes(100),
          account: mpesa,
          balance: kes(5800),
        ),
        // 50.50 paid; the message says 5,749.99 (records give 5,749.50).
        tx(2, eat(2026, 11, 11, 9), 5050, account: mpesa, balance: 574999),
        // Another 99 cents unexplained later.
        tx(3, eat(2026, 11, 12, 9), kes(100), account: mpesa, balance: 565098),
      ];
      final journal = postJournal(
        accounts: [account],
        history: history,
        categories: const {},
      );
      final unexplained = sumOn(
        journal,
        BookAccount.notYetSorted,
        source: JournalSource.balanceDifference,
      );
      final check = checkAccount(account, history);
      // Journal: 49 + 99 cents sit in Not yet sorted; the check says matches.
      expect(unexplained, -148);
      expect(
        check.status,
        BalanceStatus.off,
        reason:
            'journal holds ${-unexplained} minor in Not yet sorted but the '
            'check says ${check.status.name} with ${check.gaps.length} gaps',
      );
    });
  });

  group('B3 rounding', () {
    final account = AccountOpening(
      id: mpesa,
      type: AccountType.mpesa,
      openingBalanceMinor: 0,
      openingDate: eat(2026, 11, 1, 0),
    );

    test('one difference within a unit still matches', () {
      final history = [
        tx(
          1,
          eat(2026, 11, 10, 9),
          kes(100),
          account: mpesa,
          balance: kes(5800),
        ),
        tx(2, eat(2026, 11, 11, 9), 5050, account: mpesa, balance: 574999),
      ];
      final check = checkAccount(account, history);
      expect(check.gaps, isEmpty);
      expect(check.status, BalanceStatus.matches);
    });

    test('small differences add up within one month only', () {
      final history = [
        tx(
          1,
          eat(2026, 11, 10, 9),
          kes(100),
          account: mpesa,
          balance: kes(5800),
        ),
        // 60 cents off in November, 60 cents off in December.
        tx(2, eat(2026, 11, 30, 9), kes(100), account: mpesa, balance: 570060),
        tx(3, eat(2026, 12, 1, 9), kes(100), account: mpesa, balance: 560120),
      ];
      expect(checkAccount(account, history).gaps, isEmpty);
    });

    test('once they add up, the gap is rounding and holds the sum', () {
      final history = [
        tx(
          1,
          eat(2026, 11, 10, 9),
          kes(100),
          account: mpesa,
          balance: kes(5800),
        ),
        tx(2, eat(2026, 11, 11, 9), 5050, account: mpesa, balance: 574999),
        tx(3, eat(2026, 11, 12, 9), kes(100), account: mpesa, balance: 565098),
      ];
      final check = checkAccount(account, history);
      final gap = check.gaps.single;
      expect(gap.hints.single.cause, GapCause.rounding);
      expect(gap.gapMinor, 148);
      expect(gap.from.id, 1);
      expect(gap.to.id, 3);
      expect(check.status, BalanceStatus.off);
    });
  });
}
