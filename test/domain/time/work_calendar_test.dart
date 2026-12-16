// Work calendar spans and times (doc 07 V3).
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/domain/time/work_calendar.dart';

void main() {
  final wed = CalendarDate(2026, 12, 16);

  test('Day, Week (Monday first) and Month ranges', () {
    expect(CalendarSpan.day.range(wed), (from: wed, to: wed));
    expect(CalendarSpan.week.range(wed), (
      from: CalendarDate(2026, 12, 14),
      to: CalendarDate(2026, 12, 20),
    ));
    expect(CalendarSpan.month.range(CalendarDate(2027, 2, 9)), (
      from: CalendarDate(2027, 2, 1),
      to: CalendarDate(2027, 2, 28),
    ));
  });

  test('steps; a month step keeps the day inside the month', () {
    expect(CalendarSpan.day.step(wed, -1), CalendarDate(2026, 12, 15));
    expect(CalendarSpan.week.step(wed, 1), CalendarDate(2026, 12, 23));
    expect(
      CalendarSpan.month.step(CalendarDate(2027, 1, 31), 1),
      CalendarDate(2027, 2, 28),
    );
    expect(
      CalendarSpan.month.step(CalendarDate(2027, 1, 15), -1),
      CalendarDate(2026, 12, 15),
    );
  });

  test('times of day and durations', () {
    final at = instantAt(wed, '9:05')!;
    expect(clockTime(at), '09:05');
    expect(at.difference(wed.startInstant), const Duration(minutes: 545));
    expect(instantAt(wed, '24:00'), isNull);
    expect(instantAt(wed, 'noon'), isNull);
    expect(hoursAndMinutes(45), '45m');
    expect(hoursAndMinutes(120), '2h');
    expect(hoursAndMinutes(90), '1h 30m');
  });
}
