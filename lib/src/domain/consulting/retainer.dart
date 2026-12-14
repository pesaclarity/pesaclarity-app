import '../time/calendar.dart';

/// Where one month of a retainer stands (mockup 06 C), worked out from its
/// invoice, never stored.
enum RetainerStatus {
  planned('Planned'),
  sent('Sent'),
  paid('Paid');

  const RetainerStatus(this.label);

  final String label;
}

/// [RetainerStatus] of a month: no invoice is planned; an invoice paid in
/// full is paid; otherwise sent.
RetainerStatus retainerStatus({
  required bool hasInvoice,
  int totalMinor = 0,
  int paidMinor = 0,
}) {
  if (!hasInvoice) return RetainerStatus.planned;
  return paidMinor >= totalMinor && totalMinor > 0
      ? RetainerStatus.paid
      : RetainerStatus.sent;
}

/// "At current pace": the day [budgetMinor] runs out if billing goes on
/// as it has from [since] to [today] ([usedMinor] so far). Null when
/// nothing is used yet or no day has passed, so there is no pace to tell;
/// [today] when the budget is used already. Whole days, rounded up.
CalendarDate? budgetRunsOut({
  required int budgetMinor,
  required int usedMinor,
  required CalendarDate since,
  required CalendarDate today,
}) {
  if (budgetMinor <= 0 || usedMinor <= 0) return null;
  if (usedMinor >= budgetMinor) return today;
  final days = since.daysUntil(today);
  if (days <= 0) return null;
  final left = budgetMinor - usedMinor;
  // left / (used / days) days, in integers.
  final more = (left * days + usedMinor - 1) ~/ usedMinor;
  return today.addDays(more);
}
