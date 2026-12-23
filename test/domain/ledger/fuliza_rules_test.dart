// Audit D2, D8: Fuliza's charges come from a versioned price list, and
// only a verified version explains a charge. Version 1 holds the figures
// the app always assumed, unverified, so no daily charge is made up from
// it. Synthetic data only; the figures are worked out by hand.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_debt.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_terms.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../helpers/fuliza_audit.dart';

void main() {
  test("the app's price list: version 1 unverified, then Safaricom's "
      'tariff verified from 1 October 2022', () {
    expect(fulizaRules.versions, hasLength(2));
    final [v1, v2] = fulizaRules.versions;
    expect(v1.version, 1);
    expect(v1.verified, isFalse);
    expect(v1.source, contains('no provider document'));
    final band = v1.bandFor(kes(1000))!;
    expect(band.accessFeeBasisPoints, 100);
    expect(band.dailyChargeBasisPoints, 100);
    expect(band.minimumDailyChargeMinor, kes(1));
    // Before version 2, nothing is explained.
    for (final day in [CalendarDate(2019, 1, 1), CalendarDate(2022, 9, 30)]) {
      expect(fulizaRules.on(day), same(v1));
      expect(fulizaRules.verifiedOn(day), isNull);
      expect(fulizaRules.chargeAllowance(kes(1000), 5, day: day), 0);
    }
    expect(v2.version, 2);
    expect(v2.verified, isTrue);
    expect(v2.effectiveFrom, CalendarDate(2022, 10, 1));
    expect(v2.source, contains('https://www.safaricom.co.ke/'));
    expect(v2.source, contains('fetched 23 Dec 2026'));
    expect(fulizaRules.verifiedOn(CalendarDate(2022, 10, 1)), same(v2));
  });

  group("Safaricom's tariff (version 2), worked by hand", () {
    final v2 = fulizaRules.versions.last;
    final start = CalendarDate(2026, 11, 2);

    test('each band\'s day, 20% excise duty added', () {
      int day(int owed) =>
          v2.dailyOn(owed, start.addDays(5), debtSince: start)!;
      expect(day(kes(100)), 0);
      expect(day(kes(100) + 1), 300); // 2.50 + 0.50
      expect(day(kes(500)), 300);
      expect(day(kes(501)), 600); // 5.00 + 1.00
      expect(day(kes(1000)), 600);
      expect(day(kes(1001)), 2160); // 18.00 + 3.60
      expect(day(kes(1500)), 2160);
      expect(day(kes(1501)), 2400); // 20.00 + 4.00
      expect(day(kes(2500)), 2400);
      expect(day(kes(2501)), 3000); // 25.00 + 5.00
      expect(day(kes(70000)), 3000);
    });

    test('a draw of 300 held 5 days: three free days, then 3.00 twice', () {
      // Drawn on 2 November with its printed 3.00 access fee: 303 owed.
      // 3, 4 and 5 November are free; 6 and 7 November cost 3.00 each.
      expect(
        fulizaRules.dailyAllowances(
          kes(303),
          5,
          day: CalendarDate(2026, 11, 7),
          debtSince: start,
        ),
        [0, 0, 0, 300, 300],
      );
      // A draw of 100 (+1.00) on 7 November prints 303 + 101 + 6 = 410.
      final entries = [
        msg(1, eat(2026, 11, 2, 9), kes(300), balance: 0),
        draw(2, eat(2026, 11, 2, 9, 0, 20), kes(300), kes(3), owed: kes(303)),
        msg(3, eat(2026, 11, 7, 9), kes(100), balance: 0),
        draw(4, eat(2026, 11, 7, 9, 0, 20), kes(100), kes(1), owed: kes(410)),
      ];
      expect(FulizaDebt.of(entries).charges, [
        FulizaDailyCharge(CalendarDate(2026, 11, 6), kes(3)),
        FulizaDailyCharge(CalendarDate(2026, 11, 7), kes(3)),
      ]);
      final j = journal(entries);
      expect(chargesIn(j), kes(3 + 1 + 6));
      expect(notYetSortedIn(j), 0);
      expect(owedIn(j), kes(410));
    });

    test('a draw of 1,200 held 2 days: 21.60 a day, no free days', () {
      // 1,200 + 12.00 access fee = 1,212 owed on 2 November; a draw of
      // 100 (+1.00) on 4 November prints 1,212 + 101 + 43.20 = 1,356.20.
      final entries = [
        msg(1, eat(2026, 11, 2, 9), kes(1200), balance: 0),
        draw(
          2,
          eat(2026, 11, 2, 9, 0, 20),
          kes(1200),
          kes(12),
          owed: kes(1212),
        ),
        msg(3, eat(2026, 11, 4, 9), kes(100), balance: 0),
        draw(
          4,
          eat(2026, 11, 4, 9, 0, 20),
          kes(100),
          kes(1),
          owed: kes(1356.20),
        ),
      ];
      expect(FulizaDebt.of(entries).charges, [
        FulizaDailyCharge(CalendarDate(2026, 11, 3), 2160),
        FulizaDailyCharge(CalendarDate(2026, 11, 4), 2160),
      ]);
      final j = journal(entries);
      expect(chargesIn(j), kes(12 + 1) + 4320);
      expect(notYetSortedIn(j), 0);
    });

    test('at most 30.00 a day: more than that stays unexplained', () {
      // 5,000 + 50.00 = 5,050 owed on 2 November; a draw of 100 (+1.00)
      // on 4 November prints 5,221: 70 beyond 5,151. Two days at the
      // 30.00 cap explain 60; 10 waits in Not yet sorted.
      expect(v2.maximumDailyChargeMinor, kes(30));
      expect(
        fulizaRules.chargeAllowance(
          kes(5050),
          2,
          day: CalendarDate(2026, 11, 4),
          debtSince: start,
        ),
        kes(60),
      );
      final entries = [
        msg(1, eat(2026, 11, 2, 9), kes(5000), balance: 0),
        draw(
          2,
          eat(2026, 11, 2, 9, 0, 20),
          kes(5000),
          kes(50),
          owed: kes(5050),
        ),
        msg(3, eat(2026, 11, 4, 9), kes(100), balance: 0),
        draw(4, eat(2026, 11, 4, 9, 0, 20), kes(100), kes(1), owed: kes(5221)),
      ];
      final j = journal(entries);
      expect(chargesIn(j), kes(50 + 1 + 60));
      expect(notYetSortedIn(j), kes(10));
      expect(owedIn(j), kes(5221));
    });

    test('a debt already owed on 1 October 2022 keeps the old, unverified '
        'price until cleared', () {
      // Drawn 28 September 2022; 3 October prints 1,141: the 30 stays
      // unexplained.
      final entries = [
        msg(1, eat(2022, 9, 28, 9), kes(1000), balance: 0),
        draw(
          2,
          eat(2022, 9, 28, 9, 0, 20),
          kes(1000),
          kes(10),
          owed: kes(1010),
        ),
        msg(3, eat(2022, 10, 3, 9), kes(100), balance: 0),
        draw(4, eat(2022, 10, 3, 9, 0, 20), kes(100), kes(1), owed: kes(1141)),
      ];
      final opened2022 = AccountOpening(
        id: 1,
        type: AccountType.mpesa,
        openingBalanceMinor: 0,
        openingDate: eat(2022, 9, 1, 0),
      );
      expect(FulizaDebt.of(entries).charges, isEmpty);
      final j = journal(entries, account: opened2022);
      expect(chargesIn(j), kes(10 + 1));
      expect(notYetSortedIn(j), kes(30));
    });

    test('a same-day figure holds no daily charge', () {
      expect(
        fulizaRules.chargeAllowance(kes(1212), 0, day: start, debtSince: start),
        0,
      );
    });
  });

  group('a price list verified from 1 November', () {
    final rules = FulizaRules([
      fulizaRules.versions.first,
      FulizaRuleVersion(
        version: 2,
        effectiveFrom: CalendarDate(2026, 11, 1),
        bands: fulizaRules.versions.first.bands,
        source: 'Test only: synthetic, no provider document.',
        verified: true,
        atLeastOneDay: true,
      ),
    ]);

    test('picks the version in force on each day', () {
      expect(rules.on(CalendarDate(2026, 10, 31))!.version, 1);
      expect(rules.verifiedOn(CalendarDate(2026, 10, 31)), isNull);
      expect(rules.verifiedOn(CalendarDate(2026, 11, 1))!.version, 2);
      // 1% of 1,000 a day for 3 days.
      expect(
        rules.chargeAllowance(kes(1000), 3, day: CalendarDate(2026, 11, 3)),
        kes(30),
      );
    });

    // 1,000 (+10) drawn; three days later a draw of 100 (+1) prints
    // 1,141 owed: 30 beyond the 1,111 the draws and fees add up to.
    test('before it, the 30 a total shows is unexplained, not a charge', () {
      // Draws on 25 and 28 October.
      final entries = [
        msg(1, eat(2026, 10, 25, 9), kes(1000), balance: 0),
        draw(
          2,
          eat(2026, 10, 25, 9, 0, 20),
          kes(1000),
          kes(10),
          owed: kes(1010),
        ),
        msg(3, eat(2026, 10, 28, 9), kes(100), balance: 0),
        draw(4, eat(2026, 10, 28, 9, 0, 20), kes(100), kes(1), owed: kes(1141)),
      ];
      expect(FulizaDebt.of(entries, rules: rules).charges, isEmpty);
      final j = journal(entries, rules: rules);
      expect(chargesIn(j), kes(10 + 1));
      expect(notYetSortedIn(j), kes(30));
      expect(owedIn(j), kes(1141));
    });

    test('from it, the same 30 is three days of daily charges', () {
      // Draws on 2 and 5 November: 10 a day on 3, 4 and 5 November.
      final entries = [
        msg(1, eat(2026, 11, 2, 9), kes(1000), balance: 0),
        draw(
          2,
          eat(2026, 11, 2, 9, 0, 20),
          kes(1000),
          kes(10),
          owed: kes(1010),
        ),
        msg(3, eat(2026, 11, 5, 9), kes(100), balance: 0),
        draw(4, eat(2026, 11, 5, 9, 0, 20), kes(100), kes(1), owed: kes(1141)),
      ];
      expect(FulizaDebt.of(entries, rules: rules).charges, [
        FulizaDailyCharge(CalendarDate(2026, 11, 3), kes(10)),
        FulizaDailyCharge(CalendarDate(2026, 11, 4), kes(10)),
        FulizaDailyCharge(CalendarDate(2026, 11, 5), kes(10)),
      ]);
      final j = journal(entries, rules: rules);
      expect(chargesIn(j), kes(10 + 1 + 30));
      expect(notYetSortedIn(j), 0);
      expect(
        [
          for (final e in j)
            if (e.source == JournalSource.fulizaCharge) e.memo,
        ],
        [
          'fuliza-charge/2026-11-03',
          'fuliza-charge/2026-11-04',
          'fuliza-charge/2026-11-05',
        ],
      );
    });
  });
}
