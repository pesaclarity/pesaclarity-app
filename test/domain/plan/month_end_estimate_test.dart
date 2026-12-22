import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/plan/month_end_estimate.dart';

void main() {
  test('none in the first week', () {
    expect(
      monthEndEstimate(
        [(plannedMinor: 500000, actualMinor: 100000, dayToDay: true)],
        day: 6,
        daysInMonth: 30,
      ),
      isNull,
    );
  });

  test('day-to-day at its pace, bills as planned or as paid', () {
    final estimate = monthEndEstimate(
      [
        // 3,000 in 10 days of 30: 9,000.
        (plannedMinor: 500000, actualMinor: 300000, dayToDay: true),
        // Rent not paid yet: 15,000.
        (plannedMinor: 1500000, actualMinor: 0, dayToDay: false),
        // Water paid above plan: what was paid.
        (plannedMinor: 100000, actualMinor: 125000, dayToDay: false),
      ],
      day: 10,
      daysInMonth: 30,
    );
    expect(estimate, 900000 + 1500000 + 125000);
  });

  test('a refund-heavy budget never counts below nothing', () {
    expect(
      monthEndEstimate(
        [(plannedMinor: 100000, actualMinor: -5000, dayToDay: true)],
        day: 15,
        daysInMonth: 30,
      ),
      0,
    );
  });

  test('on the last day, what was spent', () {
    expect(
      monthEndEstimate(
        [(plannedMinor: 500000, actualMinor: 420000, dayToDay: true)],
        day: 31,
        daysInMonth: 31,
      ),
      420000,
    );
  });
}
