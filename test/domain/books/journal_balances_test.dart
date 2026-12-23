import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/insights/leakage.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_terms.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../helpers/balance_oracle.dart' as oracle;
import '../fixtures.dart';
import 'journal_test.dart' as month;

final mpesa = AccountOpening(
  id: 1,
  type: AccountType.mpesa,
  openingBalanceMinor: kes(300),
  openingDate: eat(2026, 11, 1, 0),
);

LedgerEntry mp(
  int id,
  DateTime at,
  int amount, {
  bool inflow = false,
  TransactionKind kind = TransactionKind.till,
  int fee = 0,
  int? balance,
  int? claimed,
  int? owedAfter,
}) => LedgerEntry(
  id: id,
  accountId: 1,
  occurredAt: at,
  amountMinor: amount,
  direction: inflow
      ? TransactionDirection.inflow
      : TransactionDirection.outflow,
  kind: kind,
  feeMinor: fee,
  balanceAfterMinor: balance,
  claimedBalanceMinor: claimed,
  owedAfterMinor: owedAfter,
);

void main() {
  group('a Fuliza draw that funded a payment whose balance was a claim left '
      'out', () {
    // 300 in the wallet, a 1,300 payment; its balance, typed while checking
    // the message, says 500, which does not follow, so it is left out.
    // Fuliza's message two minutes later lent the 1,000 that paid for it.
    final history = [
      mp(1, eat(2026, 11, 2, 9), kes(100), balance: kes(200)),
      mp(2, eat(2026, 11, 6), kes(1300), claimed: kes(500)),
      mp(
        3,
        eat(2026, 11, 6, 12, 2),
        kes(1000),
        inflow: true,
        kind: TransactionKind.fulizaDraw,
        fee: kes(10),
        owedAfter: kes(1010),
      ),
    ];
    final journal = JournalBalances.ofRecords([mpesa], history);
    final after = eat(2026, 11, 7);

    test('counts the draw: 100 short, not 1,100', () {
      // 200 - 1,300 + 1,000 lent.
      expect(journal.walletAt(mpesa, at: after), -kes(100));
      expect(journal.fulizaOwedAt(mpesa, at: after), kes(1010));
      expect(journal.heldAt(mpesa, at: after), -kes(1110));
      // Nothing is left in transit: the draw reached the payment.
      expect(
        journal.balanceOf(
          BookAccount.moneyInTransit,
          currency: 'KES',
          at: after,
        ),
        0,
      );
    });

    test('the walk agrees: a draw never pairs with a payment whose balance '
        'did not reach 0 (D3)', () {
      expect(oracle.balanceAt(mpesa, history, at: after), -kes(100));
    });
  });

  test('Fuliza owed at a past instant is what the whole history says', () {
    // 1,010 owed; money in shows 2,000 in the wallet, and a repayment
    // message follows five minutes later, as on a statement.
    final history = [
      mp(1, eat(2026, 11, 2, 9), kes(1300), balance: 0),
      mp(
        2,
        eat(2026, 11, 2, 9, 1),
        kes(1000),
        inflow: true,
        kind: TransactionKind.fulizaDraw,
        fee: kes(10),
        owedAfter: kes(1010),
      ),
      mp(
        3,
        eat(2026, 11, 3, 10),
        kes(2000),
        inflow: true,
        kind: TransactionKind.received,
        balance: kes(2000),
      ),
      mp(
        4,
        eat(2026, 11, 3, 10, 5),
        kes(1010),
        kind: TransactionKind.fulizaRepayment,
        balance: kes(990),
      ),
    ];
    final journal = JournalBalances.ofRecords([mpesa], history);
    final between = eat(2026, 11, 3, 10, 2);
    // Until the repayment, Fuliza is still owed: the money in had not
    // been taken for it yet.
    expect(journal.fulizaOwedAt(mpesa, at: between), kes(1010));
    expect(journal.heldAt(mpesa, at: between), kes(990));
    // Encoded the defect (D-wallet): the walk read only what came
    // before, took the 2,000 in the wallet to mean Fuliza was clear, and
    // this expected 0. Owner decision (23 Dec 2026): a balance alone
    // never clears Fuliza, so it now agrees with the journal.
    expect(oracle.fulizaOwedAt(mpesa, history, at: between), kes(1010));
    // Afterwards both agree.
    final later = eat(2026, 11, 4);
    expect(journal.fulizaOwedAt(mpesa, at: later), 0);
    expect(journal.walletAt(mpesa, at: later), kes(990));
  });

  test('Fuliza terms come from one place', () {
    // Encoded the defect (D2, D8): this read an access fee worked out at
    // 1% (accessFee) from figures no provider document backs. The rules
    // are now a versioned table; version 1 keeps the figures, unverified,
    // and no fee is ever worked out from it.
    // Owner decision (23 Dec 2026, D2/D8): Safaricom's tariff is version 2
    // from 1 October 2022, so version 1 is the one in force before then.
    final day = CalendarDate(2022, 9, 1);
    final v1 = fulizaRules.on(day)!;
    expect(v1.version, 1);
    expect(v1.verified, isFalse);
    expect(v1.source, isNotEmpty);
    // 1% a day, at least 1.00 a day.
    expect(v1.chargeAllowance(kes(1515), 4), 6060);
    expect(v1.chargeAllowance(kes(50), 3), kes(3));
    expect(v1.chargeAllowance(kes(50000), 2), kes(1000));
    expect(v1.chargeAllowance(kes(50000), 0), kes(500));
    // Unverified, it allows no charge at all.
    expect(fulizaRules.verifiedOn(day), isNull);
    expect(fulizaRules.chargeAllowance(kes(1515), 4, day: day), 0);
    // From 1 October 2022, version 2: 1,515 owed since 28 Oct 2026 is in
    // the 1,501-2,500 band, 24.00 a day, so 4 days allow 96.00.
    final later = CalendarDate(2026, 11, 1);
    expect(fulizaRules.verifiedOn(later)!.version, 2);
    expect(
      fulizaRules.chargeAllowance(
        kes(1515),
        4,
        day: later,
        debtSince: CalendarDate(2026, 10, 28),
      ),
      kes(96),
    );
  });

  test('Insights count Fuliza charges the balances show, from the journal', () {
    final history = month.messyMonth();
    final journal = JournalBalances.ofRecords(
      month.accounts,
      history,
      categories: month.categories,
    );
    final from = eat(2026, 11, 1, 0);
    final to = eat(2026, 12, 1, 0);
    final withJournal = LeakageBreakdown.of(
      history,
      from: from,
      to: to,
      journal: journal,
    );
    // Access fees 10 and 6 from the draw messages only. The 5 access fee
    // of a draw no message showed and the 15 M-Pesa kept beyond the known
    // debt are gaps, not charges (audit D2, D8; this expected 10 + 6 + 5 +
    // 15, the defect).
    expect(withJournal.fulizaMinor, kes(10 + 6));
    final messagesOnly = LeakageBreakdown.of(history, from: from, to: to);
    // Both ways read the same charges.
    expect(withJournal.costsMinor - messagesOnly.costsMinor, 0);
  });
}
