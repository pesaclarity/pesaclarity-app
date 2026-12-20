import '../time/calendar.dart';

/// How far back a Fuliza message keeps Fuliza tracked, in months: with no
/// Fuliza draw or repayment in that time, Fuliza is not tracked in any way.
const fulizaRecentMonths = 3;

/// Where [fulizaRecentMonths] start, counted back from [newest]'s day: the
/// newest of the space's records.
DateTime fulizaRecentSince(DateTime newest) {
  final today = CalendarDate.local(newest);
  return CalendarDate(
    today.year,
    today.month - fulizaRecentMonths,
    today.day,
  ).startInstant;
}

/// Whether a space shows Fuliza. Not everyone uses Fuliza, so it shows only
/// while a Fuliza message from the last [fulizaRecentMonths] is among the
/// records ([seen]), and the person can stop tracking it ([tracked], on
/// until they switch it off).
///
/// Hidden, nothing changes in the books: every draw, repayment and charge
/// is still posted to Fuliza owed and Fuliza charges as before, so each
/// reported balance still adds up and nothing lands in Not yet sorted. The
/// screens only leave Fuliza out: M-Pesa shows its wallet, the balance
/// M-Pesa reports, and no debt.
class FulizaTracking {
  const FulizaTracking({required this.seen, required this.tracked});

  /// No recent Fuliza message: nothing to show.
  static const unseen = FulizaTracking(seen: false, tracked: true);

  /// A Fuliza draw or repayment from the last [fulizaRecentMonths] of the
  /// space's records, counted back from the newest. Without one, Fuliza is not tracked in any
  /// way: no owed, no rows, nothing worked out from balances.
  final bool seen;

  /// The person's "Track Fuliza" switch, on by default.
  final bool tracked;

  /// Whether Fuliza shows anywhere in the space.
  bool get shown => seen && tracked;

  @override
  bool operator ==(Object other) =>
      other is FulizaTracking && other.seen == seen && other.tracked == tracked;

  @override
  int get hashCode => Object.hash(seen, tracked);
}
