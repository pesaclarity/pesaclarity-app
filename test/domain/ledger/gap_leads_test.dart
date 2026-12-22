import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/gap_leads.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';

import '../fixtures.dart';

const mpesa = 41;
const bank = 42;
const cash = 43;
const third = 44;

final mp = AccountOpening(
  id: mpesa,
  type: AccountType.mpesa,
  openingBalanceMinor: 0,
  openingDate: eat(2026, 11, 1, 0),
);

LedgerEntry entry(
  int id,
  int amount, {
  required DateTime at,
  int accountId = mpesa,
  bool into = false,
  TransactionKind kind = TransactionKind.till,
  int? balance,
  int? pair,
  int? transferAccountId,
}) => LedgerEntry(
  id: id,
  accountId: accountId,
  occurredAt: at,
  amountMinor: amount,
  direction: into ? TransactionDirection.inflow : TransactionDirection.outflow,
  kind: kind,
  balanceAfterMinor: balance,
  transferPairId: pair,
  transferAccountId: transferAccountId,
);

/// M-Pesa said 5,800, then 3,800 with nothing recorded between: 2,000
/// out is missing.
List<LedgerEntry> twoBalances({int after = 380000}) => [
  entry(1, kes(100), at: eat(2026, 11, 10, 9), balance: kes(5800)),
  entry(2, kes(0), at: eat(2026, 11, 12, 9), balance: after),
];

BalanceGap gapOf(List<LedgerEntry> all) => checkAccount(mp, all).gaps.single;

void main() {
  group('went to your other account', () {
    // The bank's side of the move came in; M-Pesa's side never did.
    final bankSide = entry(
      10,
      kes(2000),
      at: eat(2026, 11, 11, 9),
      accountId: bank,
      into: true,
      kind: TransactionKind.bank,
    );

    test('the other side of exactly the gap is a lead, a question only: '
        'an equal amount is not proof (C5)', () {
      final all = [...twoBalances(), bankSide];
      final leads = gapPicture(mp, gapOf(all), all).leads;
      final lead = leads.whereType<OwnMoveLead>().single;
      expect(lead.entry.id, 10);
      expect(lead.exact, isFalse);
    });

    test('exact when the row itself names this account', () {
      final named = entry(
        10,
        kes(2000),
        at: eat(2026, 11, 11, 9),
        accountId: bank,
        into: true,
        kind: TransactionKind.bank,
        transferAccountId: mpesa,
      );
      final all = [...twoBalances(), named];
      final lead = gapPicture(
        mp,
        gapOf(all),
        all,
      ).leads.whereType<OwnMoveLead>().single;
      expect(lead.exact, isTrue);
    });

    test('a row filed as income or spending, or hidden, is not offered '
        '(C5)', () {
      for (final other in [
        LedgerEntry(
          id: 10,
          accountId: bank,
          occurredAt: eat(2026, 11, 11, 9),
          amountMinor: kes(2000),
          direction: TransactionDirection.inflow,
          kind: TransactionKind.bank,
          categoryId: 7,
          categoryType: CategoryType.income,
        ),
        bankSide.copyWith(hiddenFromTotals: true),
      ]) {
        final all = [...twoBalances(), other];
        expect(
          gapPicture(mp, gapOf(all), all).leads.whereType<OwnMoveLead>(),
          isEmpty,
        );
      }
    });

    test('adding this side, paired, makes the balances add up', () {
      final here = entry(
        99,
        kes(2000),
        at: eat(2026, 11, 11, 9),
        kind: TransactionKind.sent,
        pair: 10,
      );
      final all = [
        ...twoBalances(),
        here,
        bankSide.copyWith(transferPairId: 99),
      ];
      expect(checkAccount(mp, all).gaps, isEmpty);
      // A move between own accounts, never spending.
      expect(roleOf(here), LedgerRole.ownTransfer);
    });

    test('one already waiting for a third account is not offered', () {
      final all = [
        ...twoBalances(),
        entry(
          10,
          kes(2000),
          at: eat(2026, 11, 11, 9),
          accountId: bank,
          into: true,
          kind: TransactionKind.bank,
          transferAccountId: third,
        ),
      ];
      expect(
        gapPicture(mp, gapOf(all), all).leads.whereType<OwnMoveLead>(),
        isEmpty,
      );
    });
  });

  group('cash withdrawal not recorded', () {
    test('a round gap alone is no lead: its size is not evidence (B8)', () {
      for (final after in [kes(3800), kes(3771), kes(7800)]) {
        final all = twoBalances(after: after);
        expect(gapPicture(mp, gapOf(all), all).leads, isEmpty);
      }
    });

    test('added as a move into Cash, the balances add up and nothing is '
        'spent', () {
      final out = entry(
        98,
        kes(2000),
        at: eat(2026, 11, 11, 9),
        kind: TransactionKind.withdrawal,
        pair: 99,
      );
      final into = entry(
        99,
        kes(2000),
        at: eat(2026, 11, 11, 9),
        accountId: cash,
        into: true,
        kind: TransactionKind.withdrawal,
        pair: 98,
      );
      final all = [...twoBalances(), out, into];
      expect(checkAccount(mp, all).gaps, isEmpty);
      expect(roleOf(out), LedgerRole.ownTransfer);
      expect(roleOf(into), LedgerRole.ownTransfer);
      expect(spendingOf(out), 0);
    });
  });
}
