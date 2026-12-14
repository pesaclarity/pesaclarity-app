import '../time/calendar.dart';

/// Months closed by the person (doc 15 §A.2.2). Policy, approved by the
/// owner 2026-12-14: post-forward. A change to a closed month is never
/// written into it; it posts as a dated correction in the current open
/// period, with a reference to the original.
class ClosedPeriods {
  const ClosedPeriods(this.periods);

  /// `YYYY-MM` keys.
  final Set<String> periods;

  static String keyOf(YearMonth m) =>
      '${m.year.toString().padLeft(4, '0')}-${m.month.toString().padLeft(2, '0')}';

  bool isClosed(CalendarDate day) => periods.contains(keyOf(day.yearMonth));

  /// Where a change dated [original] posts, when [today] is the day it is
  /// made: [original] itself while its month is open; otherwise [today]
  /// when today's month is open, or else the first day of the first open
  /// month after it.
  CalendarDate postingDay(CalendarDate original, CalendarDate today) {
    if (!isClosed(original)) return original;
    var day = today;
    while (isClosed(day)) {
      final m = day.yearMonth;
      day = m.month == 12
          ? CalendarDate(m.year + 1, 1, 1)
          : CalendarDate(m.year, m.month + 1, 1);
    }
    return day;
  }

  /// The reason a forwarded correction carries: the closed month and the
  /// original it corrects.
  static String correctionReason(CalendarDate original, String reference) =>
      'Correction to ${keyOf(original.yearMonth)} (closed): $reference';
}

/// What the person said about one reconciliation gap (doc 15 §A.2.1):
/// each gap is its own item, never netted with another.
enum ExceptionChoice {
  /// Still waiting for the money or the record: stays open, with a note.
  stillWaiting,

  /// Ignored: written off with a reason, kept as a record.
  ignored,
}
