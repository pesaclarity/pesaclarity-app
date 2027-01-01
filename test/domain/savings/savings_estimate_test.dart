import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/savings/rate_history.dart';
import 'package:pesaclarity/src/domain/savings/savings_account.dart';
import 'package:pesaclarity/src/domain/savings/savings_estimate.dart';
import 'package:pesaclarity/src/domain/savings/savings_pockets.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

// Worked by hand at 10% (1,000): KES 36,500.00 earns KES 10.00 a day,
// KES 73,000.00 earns KES 20.00. Times are mid-morning in UTC, the same
// day in Nairobi.

void main() {
  DateTime on(int day) => DateTime.utc(2026, 12, day, 6);

  SavingsEntry move(int id, int day, int minor) => SavingsEntry(
    transactionId: id,
    kind: minor > 0 ? SavingsEntryKind.paidIn : SavingsEntryKind.takenOut,
    at: on(day),
    amountMinor: minor.abs(),
    pocketId: 1,
  );

  SavingsAccountSummary account(
    List<SavingsEntry> entries, [
    List<PocketReading> readings = const [],
  ]) => SavingsAccountSummary.of(
    accountId: 7,
    name: 'M-Shwari',
    productId: 'mshwari',
    currency: 'KES',
    pockets: const [PocketFacts(id: 1, code: '', name: 'M-Shwari')],
    entries: entries,
    readings: {1: readings},
  );

  final tenPercent = RateSchedule([
    RatePeriod(from: CalendarDate(2026, 11, 1), basisPoints: 1000),
  ]);

  test('with no balance read: from the first payment, on what was paid in', () {
    // 1 and 2 Dec on KES 36,500; 3 and 4 Dec on KES 73,000: KES 60.00.
    final a = account([move(1, 1, 3650000), move(2, 3, 3650000)]);
    final e = savingsEstimate(a, tenPercent, CalendarDate(2026, 12, 5))!;
    expect(
      (e.grossMinor, e.from, e.days),
      (6000, CalendarDate(2026, 12, 1), 4),
    );
  });

  test('from the latest balance read, on what it held each day after', () {
    // Read KES 73,000 on 3 Dec; KES 36,500 taken out on 4 Dec. 3 Dec on
    // KES 73,000, 4 and 5 Dec on KES 36,500: KES 40.00. The days before
    // the reading are not estimated: what it held then is not known.
    final a = account(
      [move(1, 1, 3650000), move(2, 4, -3650000)],
      [PocketReading(at: on(3), balanceMinor: 7300000)],
    );
    expect(a.balanceMinor, 3650000);
    final e = savingsEstimate(a, tenPercent, CalendarDate(2026, 12, 6))!;
    expect(
      (e.grossMinor, e.from, e.days),
      (4000, CalendarDate(2026, 12, 3), 3),
    );
  });

  test('interest from a reading is in what it held from that day, and '
      'marks the day real interest landed (HX-42)', () {
    // KES 73,000 paid in on 1 Dec; read KES 73,001 on 3 Dec (KES 1.00
    // interest); KES 36,500 taken out on 4 Dec. 3 Dec on KES 73,001, 4 and
    // 5 Dec on KES 36,501, at 10% simple:
    // (7,300,100 + 2 x 3,650,100) x 1,000 / 3,650,000 = 4000.05: KES 40.00.
    final a = account(
      [
        move(1, 1, 7300000),
        SavingsEntry(
          transactionId: 2,
          kind: SavingsEntryKind.interest,
          at: on(3),
          amountMinor: 100,
          pocketId: 1,
        ),
        move(3, 4, -3650000),
      ],
      [PocketReading(at: on(3), balanceMinor: 7300100)],
    );
    expect(a.balanceMinor, 3650100);
    final e = savingsEstimate(a, tenPercent, CalendarDate(2026, 12, 6))!;
    expect(
      (e.grossMinor, e.from, e.days),
      (4000, CalendarDate(2026, 12, 3), 3),
    );
  });

  test('from the first rate when it began later', () {
    final a = account([move(1, 1, 3650000)]);
    final e = savingsEstimate(
      a,
      RateSchedule([
        RatePeriod(from: CalendarDate(2026, 12, 4), basisPoints: 1000),
      ]),
      CalendarDate(2026, 12, 6),
    )!;
    expect(
      (e.grossMinor, e.from, e.days),
      (2000, CalendarDate(2026, 12, 4), 2),
    );
  });

  test('no rate, or nothing paid in or read: no estimate', () {
    expect(
      savingsEstimate(
        account([move(1, 1, 3650000)]),
        null,
        CalendarDate(2026, 12, 6),
      ),
      isNull,
    );
    expect(
      savingsEstimate(account(const []), tenPercent, CalendarDate(2026, 12, 6)),
      isNull,
    );
  });
}
