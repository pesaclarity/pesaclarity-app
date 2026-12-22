/// Where a month's budgets are heading by its last day, at this month's
/// pace: an estimate, shown as one.

/// One budget for [monthEndEstimate]: planned, spent so far, and whether
/// it is day-to-day spending (which follows a pace) or a bill (paid as
/// planned).
typedef EstimateBudget = ({int plannedMinor, int actualMinor, bool dayToDay});

/// Days into a month before an estimate is shown: a week of spending.
const estimateFromDay = 7;

/// What [budgets] will have spent by the month's end, [day] days into a
/// month of [daysInMonth] days; null before [estimateFromDay].
///
/// A day-to-day budget carries on at its pace so far (spent / day, over
/// the whole month); a bill comes to what is planned, or more if more was
/// paid. Nothing is ever below what was spent.
int? monthEndEstimate(
  Iterable<EstimateBudget> budgets, {
  required int day,
  required int daysInMonth,
}) {
  if (day < estimateFromDay || day > daysInMonth) return null;
  var total = 0;
  for (final b in budgets) {
    final spent = b.actualMinor < 0 ? 0 : b.actualMinor;
    total += b.dayToDay
        ? spent * daysInMonth ~/ day
        : (spent > b.plannedMinor ? spent : b.plannedMinor);
  }
  return total;
}
