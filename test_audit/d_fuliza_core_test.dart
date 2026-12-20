// Audit D: Fuliza defects. Each test asserts the CORRECT behaviour, so a
// failure proves the defect. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/debts/fuliza_tracker.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_debt.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../test/helpers/fuliza_audit.dart';

void main() {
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
    // Step 11 (20 Dec 2026): no draw or fee is made up any more, and the
    // 140 is a gap. It posts as -140: the wallet paid 140 more than it
    // held, so 140 came from somewhere unrecorded (a credit to Not yet
    // sorted, as the journal signs money in). This expects +140; the sign
    // is for the owner to confirm before the test moves.
    test('the unexplained 140 stays visible (Not yet sorted) until '
        'confirmed', () {
      final j = journal(entries);
      // Money vanished: a debit gap of 140 (or an explicit, flagged
      // inference awaiting confirmation).
      expect(gapsPosted(j), kes(140));
    });
  });
}
