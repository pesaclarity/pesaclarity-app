// Audit D: Fuliza defects. Each test asserts the CORRECT behaviour, so a
// failure proves the defect. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/debts/fuliza_tracker.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balance_check.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_debt.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import 'audit_helpers.dart';

void main() {
  group('D1 repayment of Fuliza owed from before the records', () {
    // The first message the app has is a repayment of 1,000: the draw was
    // before the history began (90-day first scan, a new phone, or a lost
    // message). Nothing in the records says any of it is a charge.
    final entries = [
      msg(
        1,
        eat(2026, 10, 2, 9),
        kes(2000),
        into: true,
        kind: TransactionKind.received,
        balance: kes(1000),
      ),
      repayment(2, eat(2026, 10, 2, 9, 0, 5), kes(1000), balance: kes(1000)),
    ];

    test('journal: none of the 1,000 is a Fuliza charge (expense)', () {
      final j = journal(entries);
      expect(
        chargesIn(j),
        0,
        reason: 'a repayment of an unknown opening debt is not a charge',
      );
    });

    test('FulizaLedger (Insights role path): none of it is a fee', () {
      final ledger = FulizaLedger.of(entries);
      expect(ledger.feeOf(entries[1]), 0);
      final totals = LedgerTotals.of(
        entries,
        from: eat(2026, 10, 1, 0),
        to: eat(2026, 11, 1, 0),
      );
      expect(totals.feesMinor, 0);
    });
  });

  group('D1c the first Fuliza total holds debt from before the records', () {
    // First messages: a 1,000 payment leaves 0; Fuliza lent 1,000 (+10) and
    // says 1,510 is owed: 500 was owed before the history began.
    final entries = [
      msg(1, eat(2026, 10, 2, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 2, 9, 0, 20), kes(1000), kes(10), owed: kes(1510)),
    ];
    test('FulizaDebt makes no charges of it (its own rule)', () {
      expect(FulizaDebt.of(entries).charges, isEmpty);
    });
    test('the journal agrees: only the 10 access fee is a charge', () {
      final j = journal(entries);
      expect(owedIn(j), kes(1510));
      expect(
        chargesIn(j),
        kes(10),
        reason: 'the 500 is an opening liability, not an expense',
      );
    });
  });

  group('D1b repayment larger than the Fuliza the app knows of', () {
    // App saw a draw of 1,000 (owed 1,010). The repayment message says
    // 2,000 repaid: a second draw's message never arrived.
    final entries = [
      msg(1, eat(2026, 10, 3, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 3, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
      msg(
        3,
        eat(2026, 10, 4, 9),
        kes(3000),
        into: true,
        kind: TransactionKind.received,
        balance: kes(1000),
      ),
      repayment(4, eat(2026, 10, 4, 9, 0, 5), kes(2000), balance: kes(1000)),
    ];
    test('the unexplained 990 is not booked as Fuliza charges', () {
      final j = journal(entries);
      // Known charges: the 10 access fee only. 990 is unexplained.
      expect(chargesIn(j), kes(10));
    });
  });

  group('D2 an unexplained shortfall becomes daily charges', () {
    // Draw 1,000 + 10 fee, owed 1,010 on 1 Oct. On 31 Oct 5,000 comes in
    // and M-Pesa reports 2,000: 3,000 short. No repayment message.
    final entries = [
      msg(1, eat(2026, 10, 1, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 1, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
      msg(
        3,
        eat(2026, 10, 31, 9),
        kes(5000),
        into: true,
        kind: TransactionKind.received,
        balance: kes(2000),
      ),
    ];
    test('charges are not invented to fill part of the gap', () {
      final j = journal(entries);
      // Evidence: 10 access fee. What else left is unexplained: 3,000 -
      // 1,010 = 1,990 in Not yet sorted, or the whole 3,000 if the
      // repayment itself is not assumed.
      expect(
        chargesIn(j),
        kes(10),
        reason:
            '303.00 of "daily charges" were inferred from a 1%/day '
            'allowance only because they close part of a gap',
      );
    });
  });

  group('D2b a missed draw between two Fuliza totals becomes charges', () {
    // Draw 1,000 (+10) owed 1,010 on 1 Oct. A 500 draw on 2 Oct is missed
    // (its notice and payment never read). On 3 Oct a 100 (+1) draw says
    // 1,616 owed. 1,616 - 1,010 - 101 = 505 is the missed draw, far beyond
    // any daily charge (even the code's own 1%/day bound: 2 x 10.10).
    final entries = [
      msg(1, eat(2026, 10, 1, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 1, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
      msg(3, eat(2026, 10, 3, 9), kes(100), balance: 0),
      draw(4, eat(2026, 10, 3, 9, 0, 20), kes(100), kes(1), owed: kes(1616)),
    ];
    test('charges stay at the evidenced access fees (+ at most a bounded '
        'daily charge); the rest is unexplained', () {
      final j = journal(entries);
      expect(chargesIn(j), lessThanOrEqualTo(kes(11) + kes(20.20)));
      expect(owedIn(j), kes(1616), reason: 'the total is M-Pesa\'s figure');
    });
  });

  group('D3 draw message stamped before the payment it funded', () {
    // 100 in. A 500 payment leaves the wallet at 0; Fuliza lent 400 (+4).
    // The draw notice is stamped 20 s BEFORE the payment's message
    // (payment SMS delayed; notices use the receive time).
    final pay = eat(2026, 10, 5, 10, 5);
    final entries = [
      msg(
        1,
        eat(2026, 10, 5, 10),
        kes(100),
        into: true,
        kind: TransactionKind.received,
        balance: kes(100),
      ),
      draw(
        2,
        pay.subtract(const Duration(seconds: 20)),
        kes(400),
        kes(4),
        owed: kes(404),
      ),
      msg(3, pay, kes(500), kind: TransactionKind.paybill, balance: 0),
    ];
    test('Fuliza owed is 404, not counted twice (walk)', () {
      expect(FulizaDebt.of(entries).owedMinor, kes(404));
    });
    test('Fuliza owed is 404, not counted twice (journal)', () {
      expect(owedIn(journal(entries)), kes(404));
    });
    test('M-Pesa opening balance stays 0 (no negative opening invented)', () {
      expect(openingOf(journal(entries)), 0);
    });
    test('only the 4.00 access fee is a charge', () {
      expect(chargesIn(journal(entries)), kes(4));
    });
    test('no balance gap', () {
      expect(checkAccount(mpesa, entries).gaps, isEmpty);
    });
  });

  group('D3b statement order: draw line before its payment, same instant', () {
    // 100 in at 10:02. At 10:05 a statement lists the Fuliza draw line
    // (400 + 4) before the 500 payment line, both stamped 10:05:00.
    final pay = eat(2026, 10, 5, 10, 5);
    final entries = [
      msg(
        1,
        eat(2026, 10, 5, 10, 2),
        kes(100),
        into: true,
        kind: TransactionKind.received,
        balance: kes(100),
      ),
      draw(2, pay, kes(400), kes(4), owed: kes(404)),
      msg(3, pay, kes(500), kind: TransactionKind.paybill, balance: 0),
    ];
    test('opening stays 0 and there is no balance gap', () {
      final j = journal(entries);
      expect(openingOf(j), 0);
      expect(gapsPosted(j), 0);
      expect(checkAccount(mpesa, entries).gaps, isEmpty);
    });
  });

  group('D4 a genuine new draw soon after a repayment is dropped', () {
    // Owed 1,010; money in 1,010 repays it (wallet 0). 25 minutes later
    // a new draw of 500 (+5), owed 505. Its payment's message is missing.
    final t = eat(2026, 10, 6, 10);
    final entries = [
      msg(1, eat(2026, 10, 5, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 5, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
      msg(
        3,
        t,
        kes(1010),
        into: true,
        kind: TransactionKind.received,
        balance: 0,
      ),
      repayment(4, t.add(const Duration(seconds: 5)), kes(1010), balance: 0),
      draw(
        5,
        t.add(const Duration(minutes: 25)),
        kes(500),
        kes(5),
        owed: kes(505),
      ),
    ];
    test('Fuliza owed is the 505 the new draw message states', () {
      expect(FulizaDebt.of(entries).owedMinor, kes(505));
      expect(owedIn(journal(entries)), kes(505));
    });
  });

  group('D5 paths that read only Fuliza messages miss automatic repayment', () {
    // Draw 1,000 (+10). Salary 5,000 arrives; M-Pesa keeps 1,010 and
    // reports 3,990. No repayment message (only the salary's).
    final entries = [
      msg(1, eat(2026, 10, 3, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 3, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
      msg(
        3,
        eat(2026, 10, 3, 15),
        kes(5000),
        into: true,
        kind: TransactionKind.received,
        balance: kes(3990),
      ),
    ];
    test('the walk/journal agree Fuliza is repaid', () {
      expect(owedIn(journal(entries)), 0);
    });
    test('FulizaTracker (Debts screen) agrees nothing is owed', () {
      final tracker = FulizaTracker.of(
        entries,
        asOf: CalendarDate(2026, 10, 31),
      );
      expect(tracker.outstandingMinor, 0);
      expect(tracker.daysOverdrawnIn(YearMonth(2026, 10)), 1);
    });
    test('LedgerTotals counts the 1,000 repaid as debt repayment', () {
      final totals = LedgerTotals.of(
        entries,
        from: eat(2026, 10, 1, 0),
        to: eat(2026, 11, 1, 0),
      );
      expect(totals.debtRepaymentMinor, kes(1000));
    });
  });

  group('D6 one month, three different Fuliza charge figures', () {
    // Draw on 30 Oct, owed 1,010. Second draw on 2 Nov of 100 (+1) whose
    // message says 1,141 owed: 30 of daily charges for 31 Oct, 1 and 2 Nov.
    final entries = [
      msg(1, eat(2026, 10, 30, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 30, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
      msg(3, eat(2026, 11, 2, 9), kes(100), balance: 0),
      draw(4, eat(2026, 11, 2, 9, 0, 20), kes(100), kes(1), owed: kes(1141)),
    ];
    test('October journal charges include the daily charge accrued on 31 '
        'Oct, as the Debts screen (FulizaDebt.chargesIn) reports', () {
      final debt = FulizaDebt.of(entries);
      final octDaily = debt.chargesIn(YearMonth(2026, 10));
      expect(octDaily, kes(10), reason: 'the oracle spreads 30 over 3 days');
      final j = journal(entries);
      final octJournal = chargesIn(
        j,
        from: eat(2026, 10, 1, 0),
        to: eat(2026, 11, 1, 0),
      );
      expect(octJournal, kes(10) /* access fee */ + octDaily);
    });
  });

  group('D7 hand-added repayment beyond what is owed', () {
    // Owed 1,010. The person adds a Fuliza repayment by hand of 1,100
    // (e.g. through "It went to Fuliza"). FulizaLedger says a manual
    // repayment is never a fee; the journal books 90 as Fuliza charges.
    final entries = [
      msg(1, eat(2026, 10, 3, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 3, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
      repayment(
        3,
        eat(2026, 10, 4, 9),
        kes(1100),
        source: TransactionSource.manual,
      ),
    ];
    test('journal and FulizaLedger agree: the 90 excess is not a charge', () {
      expect(FulizaLedger.of(entries).feeOf(entries[2]), 0);
      expect(chargesIn(journal(entries)), kes(10));
    });
  });

  group('D8 a payment the wallet could not cover becomes a Fuliza draw', () {
    // Wallet 140 (reported). A 280 payment reports 0. No Fuliza message.
    // The walk invents a draw of 140 and a 1.40 access fee. The same
    // balances are also what a missing 140 money-in, or a misread amount,
    // would show; nothing confirms Fuliza.
    final entries = [
      msg(
        1,
        eat(2026, 10, 16, 9),
        kes(140),
        into: true,
        kind: TransactionKind.received,
        balance: kes(140),
      ),
      msg(2, eat(2026, 10, 16, 10), kes(280), balance: 0),
    ];
    test('no access fee is recognised without a Fuliza message', () {
      final j = journal(entries);
      expect(
        chargesIn(j),
        0,
        reason: 'a 1.40 access fee was invented from the assumed 1% tariff',
      );
    });
    test('the unexplained 140 stays visible (Not yet sorted) until '
        'confirmed', () {
      final j = journal(entries);
      // Money vanished: a debit gap of 140 (or an explicit, flagged
      // inference awaiting confirmation).
      expect(gapsPosted(j), kes(140));
    });
  });

  group('D8b an inferred draw a later balance contradicts', () {
    // As D8, but truly a 140 money-in message was lost before the payment.
    // Later 200 arrives and M-Pesa reports 200: nothing was ever owed.
    final entries = [
      msg(
        1,
        eat(2026, 10, 16, 9),
        kes(140),
        into: true,
        kind: TransactionKind.received,
        balance: kes(140),
      ),
      msg(2, eat(2026, 10, 16, 10), kes(280), balance: 0),
      msg(
        3,
        eat(2026, 10, 17, 9),
        kes(200),
        into: true,
        kind: TransactionKind.received,
        balance: kes(200),
      ),
    ];
    test('the inferred 1.40 access fee does not survive the contradiction', () {
      final j = journal(entries);
      expect(owedIn(j), 0);
      expect(chargesIn(j), 0);
    });
  });

  group('D9 FulizaBook.walletHasMoney ignores evidence', () {
    // Owed 1,010 by draw message; a payment message later reports 50 left
    // (no inflow seen). The app clears 1,010 against Not yet sorted: that
    // is fine. Here we check the access fee of the cleared debt remains
    // the only charge.
    final entries = [
      msg(1, eat(2026, 10, 3, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 3, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
      msg(3, eat(2026, 10, 9, 9), kes(100), balance: kes(50)),
    ];
    test('only the access fee is a charge', () {
      expect(chargesIn(journal(entries)), kes(10));
    });
  });

  test('sanity: AccountOpening for M-Pesa can owe Fuliza', () {
    expect(mpesa.canOweFuliza, isTrue);
    expect(WalletWalk.of(mpesa, const []).entries, isEmpty);
  });
}
