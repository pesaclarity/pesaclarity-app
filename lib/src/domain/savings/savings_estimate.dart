import '../time/calendar.dart';
import 'rate_history.dart';
import 'savings_account.dart';

/// What [account] is estimated to have earned up to [today] (D-25): from
/// its latest balance reading, or its first payment when it has none, or
/// from its first rate when that is later; each day at the rate in force
/// that day, on what it held at the end of the day. Null with no rate, or
/// nothing ever paid in or read.
///
/// What it held each day is the balance now less every payment in and
/// out after that day. That holds back to the latest reading (each later
/// change is a payment) and, with no reading, back to the first payment.
/// The estimate is never income and never added to a confirmed figure.
EarningsEstimate? savingsEstimate(
  SavingsAccountSummary account,
  RateSchedule? rates,
  CalendarDate today,
) {
  if (rates == null || rates.isEmpty) return null;
  final setAt = account.balanceSetAt;
  final flows = [
    for (final e in account.entries) (CalendarDate.local(e.at), e.signedMinor),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  final CalendarDate known;
  if (setAt != null) {
    known = CalendarDate.local(setAt);
  } else if (flows.isNotEmpty) {
    known = flows.first.$1;
  } else {
    return null;
  }
  final firstRate = rates.periods.first.from;
  final from = firstRate.isAfter(known) ? firstRate : known;
  return EarningsEstimate.over(
    rates: rates,
    from: from,
    until: today,
    balanceOn: (day) {
      var held = account.balanceMinor;
      for (final (at, signed) in flows.reversed) {
        if (!at.isAfter(day)) break;
        held -= signed;
      }
      return held;
    },
  );
}
