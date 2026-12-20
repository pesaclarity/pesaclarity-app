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
import 'package:pesaclarity/src/domain/ledger/own_transfers.dart';

import '../test/domain/fixtures.dart';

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

  group('B6 transfer difference becomes a fee', () {
    test('an automatically paired transfer whose amounts differ (no fee '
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
      // Neither message prints a fee. 400 is 2%: the matcher pairs them.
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
      expect(pairs, [const TransferPair(1, 2)], reason: 'auto-paired');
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

  group('B9 corrections', () {
    test('a gap confirmed by a same-minute correction is still evidence-'
        'linked: the journal names the correction as its source', () {
      final account = AccountOpening(
        id: mpesa,
        type: AccountType.mpesa,
        openingBalanceMinor: 0,
        openingDate: eat(2026, 11, 1, 0),
      );
      final at = eat(2026, 11, 10, 9);
      final history = [
        tx(1, at, kes(100), account: mpesa, balance: kes(5800)),
        tx(2, at, kes(100), account: mpesa, balance: kes(9000)),
        // "It's just a correction": stated 9,000 at the same instant.
        LedgerEntry(
          id: 3,
          accountId: mpesa,
          occurredAt: at,
          amountMinor: kes(3300),
          direction: TransactionDirection.inflow,
          kind: TransactionKind.correction,
          source: TransactionSource.manual,
          balanceAfterMinor: kes(9000),
        ),
      ];
      final journal = postJournal(
        accounts: [account],
        history: history,
        categories: const {},
      );
      final diff = journal.where(
        (e) =>
            e.source == JournalSource.balanceDifference &&
            e.lines.any((l) => l.account == BookAccount.balanceCorrections),
      );
      // The confirmed gap posts under the SMS (id 2), not the correction
      // (id 3): deleting the correction later leaves no link to what it
      // authorised.
      expect(diff, isNotEmpty);
      expect(
        diff.first.sourceId,
        3,
        reason:
            'confirmed gap is keyed to the message (${diff.first.sourceId}), '
            'not the correction that authorised it',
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
