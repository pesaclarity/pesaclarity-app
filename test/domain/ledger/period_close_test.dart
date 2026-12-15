// Post-forward (owner policy 2026-12-14): a change to a closed month posts
// in the open period, never inside the closed one.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/ledger/period_close.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  const closed = ClosedPeriods({'2026-10', '2026-11'});
  final today = CalendarDate(2026, 12, 14);

  test('an open month keeps its own date', () {
    expect(
      closed.postingDay(CalendarDate(2026, 9, 3), today),
      CalendarDate(2026, 9, 3),
    );
  });

  test('a closed month posts forward to today', () {
    expect(closed.postingDay(CalendarDate(2026, 10, 3), today), today);
  });

  test('when today is closed too, the next open month', () {
    const all = ClosedPeriods({'2026-11', '2026-12'});
    expect(
      all.postingDay(CalendarDate(2026, 11, 3), today),
      CalendarDate(2027, 1, 1),
    );
  });

  test('the correction names the closed month and the original', () {
    expect(
      ClosedPeriods.correctionReason(CalendarDate(2026, 10, 3), 'entry 41'),
      'Correction to 2026-10 (closed): entry 41',
    );
  });
}
