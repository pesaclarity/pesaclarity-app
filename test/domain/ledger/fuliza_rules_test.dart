// Audit D2, D8: Fuliza's charges come from a versioned price list, and
// only a verified version explains a charge. Version 1 holds the figures
// the app always assumed, unverified, so no daily charge is made up from
// it. Synthetic data only; the figures are worked out by hand.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/books.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_debt.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_terms.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../helpers/fuliza_audit.dart';

void main() {
  test("the app's price list: version 1, its figures, not verified", () {
    expect(fulizaRules.versions, hasLength(1));
    final v1 = fulizaRules.versions.single;
    expect(v1.version, 1);
    expect(v1.verified, isFalse);
    expect(v1.source, contains('no provider document'));
    final band = v1.bandFor(kes(1000))!;
    expect(band.accessFeeBasisPoints, 100);
    expect(band.dailyChargeBasisPoints, 100);
    expect(band.minimumDailyChargeMinor, kes(1));
    // In force on every day the records can hold, but explaining nothing.
    for (final day in [CalendarDate(2019, 1, 1), CalendarDate(2026, 12, 23)]) {
      expect(fulizaRules.on(day), same(v1));
      expect(fulizaRules.verifiedOn(day), isNull);
      expect(fulizaRules.chargeAllowance(kes(1000), 5, day: day), 0);
    }
  });

  group('a price list verified from 1 November', () {
    final rules = FulizaRules([
      fulizaRules.versions.single,
      FulizaRuleVersion(
        version: 2,
        effectiveFrom: CalendarDate(2026, 11, 1),
        bands: fulizaRules.versions.single.bands,
        source: 'Test only: synthetic, no provider document.',
        verified: true,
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
