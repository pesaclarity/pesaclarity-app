// Audit D6: Fuliza's daily charges are dated on the days they accrued, in
// the journal as on the Debts screen. The D6 group is moved from
// test_audit/d_fuliza_core_test.dart unchanged once fixed; the rest guard
// the fix. Synthetic data only.
//
// Daily charges are read from M-Pesa's figures only under a verified price
// list (audit D2, D8). None is verified in the app, so these run with a
// verified test list ([verifiedTestRules]), the only change to them; the
// last group shows what the app's own list does.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_debt.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../helpers/fuliza_audit.dart';
import '../../helpers/fuliza_rules.dart';

void main() {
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
      final debt = FulizaDebt.of(entries, rules: verifiedTestRules);
      final octDaily = debt.chargesIn(YearMonth(2026, 10));
      expect(octDaily, kes(10), reason: 'the oracle spreads 30 over 3 days');
      final j = journal(entries, rules: verifiedTestRules);
      final octJournal = chargesIn(
        j,
        from: eat(2026, 10, 1, 0),
        to: eat(2026, 11, 1, 0),
      );
      expect(octJournal, kes(10) /* access fee */ + octDaily);
    });
  });

  group('D6 the fix', () {
    final october = (from: eat(2026, 10, 1, 0), to: eat(2026, 11, 1, 0));
    final november = (from: eat(2026, 11, 1, 0), to: eat(2026, 12, 1, 0));
    final draws = [
      msg(1, eat(2026, 10, 30, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 30, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
      msg(3, eat(2026, 11, 2, 9), kes(100), balance: 0),
      draw(4, eat(2026, 11, 2, 9, 0, 20), kes(100), kes(1), owed: kes(1141)),
    ];

    test('one entry a day, keyed by the draw that shows it', () {
      final daily = [
        for (final e in journal(draws, rules: verifiedTestRules))
          if (e.source == JournalSource.fulizaCharge) e,
      ];
      expect(
        [for (final e in daily) e.memo],
        [
          'fuliza-charge/2026-10-31',
          'fuliza-charge/2026-11-01',
          'fuliza-charge/2026-11-02',
        ],
      );
      expect({for (final e in daily) e.sourceId}, {4});
      for (final e in daily) {
        expect(e.isBalanced, isTrue);
        expect(e.at.isBefore(eat(2026, 11, 2, 9, 0, 20)), isTrue);
      }
    });

    test('nothing is lost: owed and charges total as before', () {
      final j = journal(draws, rules: verifiedTestRules);
      expect(owedIn(j), kes(1141));
      expect(chargesIn(j), kes(10 + 1 + 30));
      expect(notYetSortedIn(j), 0);
    });

    test('month totals count each charge in its month', () {
      final balances = JournalBalances(
        journal(draws, rules: verifiedTestRules),
      );
      int feesIn(({DateTime from, DateTime to}) m) => LedgerTotals.of(
        draws,
        from: m.from,
        to: m.to,
        journal: balances,
      ).feesMinor;
      expect(feesIn(october), kes(10 + 10));
      expect(feesIn(november), kes(1 + 20));
    });

    test('charges a repayment shows are dated too, on both paths', () {
      // Repaid on 2 Nov with 30 of daily charges; the message says nothing
      // is left.
      final repaid = [
        msg(1, eat(2026, 10, 30, 9), kes(1000), balance: 0),
        draw(
          2,
          eat(2026, 10, 30, 9, 0, 20),
          kes(1000),
          kes(10),
          owed: kes(1010),
        ),
        msg(
          3,
          eat(2026, 11, 2, 9),
          kes(5000),
          into: true,
          kind: TransactionKind.received,
          balance: kes(3960),
        ),
        repayment(
          4,
          eat(2026, 11, 2, 9, 0, 5),
          kes(1040),
          balance: kes(3960),
          owed: 0,
        ),
      ];
      final debt = FulizaDebt.of(repaid, rules: verifiedTestRules);
      expect(debt.chargesIn(YearMonth(2026, 10)), kes(10));
      expect(debt.chargesIn(YearMonth(2026, 11)), kes(20));
      final j = journal(repaid, rules: verifiedTestRules);
      expect(chargesIn(j, from: october.from, to: october.to), kes(10 + 10));
      expect(chargesIn(j, from: november.from, to: november.to), kes(20));
      expect(owedIn(j), 0);
      expect(chargesIn(j), kes(10 + 30));
    });
  });

  group('D2 with no verified price list', () {
    // The same draws: 1,000 (+10) on 30 Oct, then 100 (+1) on 2 Nov whose
    // message says 1,141 owed. 1,141 - 1,010 - 101 = 30 that no verified
    // price list explains.
    final draws = [
      msg(1, eat(2026, 10, 30, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 30, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
      msg(3, eat(2026, 11, 2, 9), kes(100), balance: 0),
      draw(4, eat(2026, 11, 2, 9, 0, 20), kes(100), kes(1), owed: kes(1141)),
    ];

    test('the 30 is not a charge: it waits in Not yet sorted', () {
      // Only the unverified version 1 in force, as before 1 October 2022.
      final j = journal(draws, rules: unverifiedTestRules);
      expect(owedIn(j), kes(1141));
      expect(chargesIn(j), kes(10 + 1));
      expect(notYetSortedIn(j), kes(30));
      expect([
        for (final e in j)
          if (e.source == JournalSource.fulizaCharge) e,
      ], isEmpty);
      expect(FulizaDebt.of(draws, rules: unverifiedTestRules).charges, isEmpty);
    });

    test("under Safaricom's tariff the 30 is daily charges", () {
      // 1,010 owed is in the 1,001-1,500 band: 21.60 a day for 31 Oct, 1
      // and 2 Nov allows 64.80, so all 30 is charges, 10 a day.
      final j = journal(draws);
      expect(chargesIn(j), kes(10 + 1 + 30));
      expect(notYetSortedIn(j), 0);
      expect(FulizaDebt.of(draws).charges, [
        FulizaDailyCharge(CalendarDate(2026, 10, 31), kes(10)),
        FulizaDailyCharge(CalendarDate(2026, 11, 1), kes(10)),
        FulizaDailyCharge(CalendarDate(2026, 11, 2), kes(10)),
      ]);
    });
  });
}
