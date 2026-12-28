import '../../core/money/money.dart';
import '../budget/until_next_money.dart';
import '../enums.dart';
import '../time/calendar.dart';
import 'debt.dart';

/// The debt instalments due from [today] until [horizon] (exclusive) that
/// no Plan bill already covers, for Safe to spend to set aside (audit
/// SB-8). A debt is covered when a recurring bill names it
/// ([coveredDebtIds]), so it is never set aside twice.
///
/// - Agreed instalments: each one due in the window, less what was repaid
///   since the last instalment before today (an early payment counts
///   towards the next one).
/// - Otherwise the next due date, from the lender's messages or typed,
///   while nothing has been repaid since; one already past is still owed
///   and set aside today. Its amount is the minimum payment; with none
///   recorded the instalment is listed with its amount not known, never
///   as 0 owed.
///
/// Debts in another currency, paid off, or with no known due date add
/// nothing. Never more than the balance. Fuliza and overdrafts add
/// nothing either: what they owe already comes off On hand.
List<BillDue> debtInstalmentsDue(
  Iterable<Debt> debts, {
  required CalendarDate today,
  required CalendarDate horizon,
  Set<int> coveredDebtIds = const {},
  String? currency,
}) {
  currency ??= BaseCurrency.code;
  final due = <BillDue>[];
  for (final debt in debts) {
    if (debt.type == DebtType.fuliza ||
        debt.type == DebtType.overdraft ||
        debt.balanceMinor <= 0 ||
        debt.currency != currency ||
        coveredDebtIds.contains(debt.id)) {
      continue;
    }
    var left = debt.balanceMinor;
    if (debt.instalments.isNotEmpty) {
      final schedule = [...debt.instalments]
        ..sort((a, b) => a.dueDate.compareTo(b.dueDate));
      CalendarDate? previous;
      for (final i in schedule) {
        if (i.dueDate.isBefore(today)) previous = i.dueDate;
      }
      var repaid = 0;
      for (final p in debt.payments) {
        if ((previous == null || p.date.isAfter(previous)) &&
            !p.date.isAfter(today)) {
          repaid += p.amountMinor;
        }
      }
      for (final i in schedule) {
        if (i.dueDate.isBefore(today) || !i.dueDate.isBefore(horizon)) {
          continue;
        }
        var amount = i.amountMinor;
        final covered = repaid < amount ? repaid : amount;
        repaid -= covered;
        amount -= covered;
        if (amount > left) amount = left;
        if (amount <= 0) continue;
        left -= amount;
        due.add(
          BillDue(name: debt.lender, due: i.dueDate, amountMinor: amount),
        );
      }
      continue;
    }
    final next = debt.nextDue;
    if (next == null || next.paidSince || !next.date.isBefore(horizon)) {
      continue;
    }
    final on = next.date.isBefore(today) ? today : next.date;
    final minimum = debt.minimumPaymentMinor;
    due.add(
      minimum > 0
          ? BillDue(
              name: debt.lender,
              due: on,
              amountMinor: minimum < left ? minimum : left,
            )
          : BillDue(
              name: debt.lender,
              due: on,
              amountMinor: 0,
              amountKnown: false,
            ),
    );
  }
  return due;
}
