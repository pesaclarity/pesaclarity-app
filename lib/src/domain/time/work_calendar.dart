import 'calendar.dart';

/// The spans the work calendar shows (doc 07 V3).
enum CalendarSpan {
  day('Day'),
  week('Week'),
  month('Month');

  const CalendarSpan(this.label);

  final String label;

  /// The days shown around [anchor], both ends included. Weeks start on
  /// Monday.
  ({CalendarDate from, CalendarDate to}) range(CalendarDate anchor) =>
      switch (this) {
        day => (from: anchor, to: anchor),
        week => (
          from: anchor.addDays(1 - anchor.weekday),
          to: anchor.addDays(7 - anchor.weekday),
        ),
        month => (
          from: CalendarDate(anchor.year, anchor.month, 1),
          to: CalendarDate(anchor.year, anchor.month + 1, 0),
        ),
      };

  /// [anchor] moved [steps] spans forward (back when negative). A month
  /// step keeps the day within the target month.
  CalendarDate step(CalendarDate anchor, int steps) => switch (this) {
    day => anchor.addDays(steps),
    week => anchor.addDays(7 * steps),
    month => () {
      final first = CalendarDate(anchor.year, anchor.month + steps, 1);
      final last = CalendarDate(first.year, first.month + 1, 0).day;
      return CalendarDate(
        first.year,
        first.month,
        anchor.day > last ? last : anchor.day,
      );
    }(),
  };
}

/// `09:05` for [t] in the person's time zone.
String clockTime(DateTime t) {
  final l = t.toUtc().add(UserTimeZone.currentOffset);
  return '${l.hour.toString().padLeft(2, '0')}:'
      '${l.minute.toString().padLeft(2, '0')}';
}

/// `1h 30m`, `45m` or `2h` for [minutes].
String hoursAndMinutes(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '${m}m';
  return m == 0 ? '${h}h' : '${h}h ${m}m';
}

/// The instant [day] at [hhmm] (`9:05` or `09:05`) in the person's time
/// zone; null when [hhmm] is not a time of day.
DateTime? instantAt(CalendarDate day, String hhmm) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(hhmm.trim());
  if (m == null) return null;
  final h = int.parse(m.group(1)!);
  final min = int.parse(m.group(2)!);
  if (h > 23 || min > 59) return null;
  return day.startInstant.add(Duration(hours: h, minutes: min));
}
