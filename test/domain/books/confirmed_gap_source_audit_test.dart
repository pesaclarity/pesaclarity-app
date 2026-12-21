// Audit B9: a gap the person confirmed with a correction posts under that
// correction, not the message. The B9 test is the audit repro, unchanged.
// Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/journal.dart';
import 'package:pesaclarity/src/domain/enums.dart';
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

  group('B9 guards', () {
    final account = AccountOpening(
      id: mpesa,
      type: AccountType.mpesa,
      openingBalanceMinor: 0,
      openingDate: eat(2026, 11, 1, 0),
    );
    final at = eat(2026, 11, 10, 9);
    LedgerEntry correction(int id, int amount, int balance) => LedgerEntry(
      id: id,
      accountId: mpesa,
      occurredAt: at,
      amountMinor: amount,
      direction: TransactionDirection.inflow,
      kind: TransactionKind.correction,
      source: TransactionSource.manual,
      balanceAfterMinor: balance,
    );

    test('an unconfirmed gap stays under its message, in Not yet sorted', () {
      final journal = postJournal(
        accounts: [account],
        history: [
          tx(1, at, kes(100), account: mpesa, balance: kes(5800)),
          tx(2, at, kes(100), account: mpesa, balance: kes(9000)),
        ],
        categories: const {},
      );
      final diff = journal.where(
        (e) => e.source == JournalSource.balanceDifference && e.sourceId == 2,
      );
      expect(diff, hasLength(1));
      expect(
        sumOn(diff.toList(), BookAccount.notYetSorted),
        -kes(3300),
        reason: 'unconfirmed: still to sort',
      );
    });

    test('the confirmed gap moves nothing but its source', () {
      final history = [
        tx(1, at, kes(100), account: mpesa, balance: kes(5800)),
        tx(2, at, kes(100), account: mpesa, balance: kes(9000)),
        correction(3, kes(3300), kes(9000)),
      ];
      final journal = postJournal(
        accounts: [account],
        history: history,
        categories: const {},
      );
      // The journal ends at the reported balance.
      expect(sumOn(journal, const BookAccount.money(mpesa)), kes(9000));
      final diffs = journal
          .where((e) => e.source == JournalSource.balanceDifference)
          .toList();
      expect(diffs.where((e) => e.sourceId == 2), isEmpty);
      final confirmed = diffs.where((e) => e.sourceId == 3).toList();
      expect(sumOn(confirmed, BookAccount.balanceCorrections), -kes(3300));
      expect(sumOn(confirmed, BookAccount.notYetSorted), 0);
      for (final e in journal) {
        expect(e.isBalanced, isTrue, reason: '$e');
      }
      final keys = [for (final e in journal) (e.source, e.sourceId)];
      expect(keys.toSet().length, keys.length);
    });

    test('one correction names one gap; another keeps its message', () {
      // Two messages in the same minute, each leaving a gap the one
      // correction confirms by wallet: only the first takes its id.
      final history = [
        tx(1, at, kes(100), account: mpesa, balance: kes(9000)),
        tx(2, at, kes(100), account: mpesa, balance: kes(9000)),
        correction(3, 0, kes(9000)),
      ];
      final journal = postJournal(
        accounts: [account],
        history: history,
        categories: const {},
      );
      final keys = [for (final e in journal) (e.source, e.sourceId)];
      expect(keys.toSet().length, keys.length, reason: '$keys');
    });
  });
}
