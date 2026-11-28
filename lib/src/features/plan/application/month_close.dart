import '../../../data/repositories/plan_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/books/journal_balances.dart';
import '../../../domain/plan/month_plan.dart';
import '../../../domain/plan/month_snapshot.dart';
import '../../../domain/plan/plan_inputs.dart';
import '../../../domain/time/calendar.dart';

/// Freezes every month that has ended since the last snapshot, oldest first,
/// so each month's arrears reach the next month's plan before it is frozen.
///
/// [firstMonth] is where history starts, used when nothing is frozen yet.
/// With the space's [journal], actuals are read from its postings (see
/// [MonthReview.of]). Returns the months frozen.
Future<List<YearMonth>> closeFinishedMonths({
  required PlanRepository plan,
  required TransactionsRepository transactions,
  required YearMonth firstMonth,
  required DateTime now,
  JournalBalances? journal,
}) async {
  final months = monthsToFreeze(
    firstMonth: firstMonth,
    lastFrozen: await plan.lastFrozenMonth(),
    now: now,
  );
  for (final month in months) {
    final entries = await transactions.ledgerEntries(
      from: month.startInstant,
      to: month.endInstant,
    );
    final review = MonthReview.of(
      await plan.monthPlan(month),
      entries,
      journal: journal,
    );
    await plan.saveSnapshot(MonthSnapshot.freeze(review, now: now));
  }
  return months;
}

/// Lowers the arrears closed months handed on once money that paid them
/// shows up in the closed month: a message read after the month was frozen,
/// a statement imported later, a payment given its category later. Without
/// this the next month keeps an arrear for a bill that was paid.
///
/// A closed month is looked at again only where more has now been paid in
/// a category than the freeze saw, or where an arrear that month started
/// with was itself just lowered. Its bills are then worked out as they now
/// stand ([MonthReview.of]), and an arrear it carried for a bill of the
/// same name and category comes down to what is still unpaid, or goes when
/// nothing is.
///
/// Only the closed months that still reach the open month are looked at:
/// the last one frozen, if it carried arrears, and each month before it
/// that carried arrears into the next, back to the first that did not. An
/// arrear in a month that carried nothing on changes nothing that is still
/// owed.
///
/// Arrears only ever come down. None is added or raised when money leaves a
/// closed month, an arrear the person renamed or moved to another category
/// is left alone, and the closed month's frozen figures stay as they were.
/// Returns whether anything changed.
Future<bool> settleCarriedArrears({
  required PlanRepository plan,
  required TransactionsRepository transactions,
  JournalBalances? journal,
}) async {
  final carrying = (await plan.monthsWithCarriedArrears()).toSet();
  final months = <YearMonth>[];
  for (
    var month = await plan.lastFrozenMonth();
    month != null && carrying.contains(month);
    month = month.previous
  ) {
    months.insert(0, month);
  }
  if (months.isEmpty) return false;
  // One read for every month looked at; each review keeps its own month's.
  final entries = await transactions.ledgerEntries(
    from: months.first.startInstant,
    to: months.last.endInstant,
  );

  // Month and category of each arrear lowered here: that month's own bills
  // are paid arrears first, so what it left unpaid changes with them.
  final lowered = <(YearMonth, int?)>{};
  for (final month in months) {
    final frozen = await plan.snapshot(month);
    if (frozen == null) continue;
    final paidAtFreeze = {
      for (final c in frozen.categories) c.categoryId: c.actualMinor,
    };
    final review = MonthReview.of(
      await plan.monthPlan(month),
      entries,
      journal: journal,
    );
    for (final category in review.categories) {
      final id = category.categoryId;
      if (!review.plan.isBillCategory(id)) continue;
      if (category.actualMinor <= (paidAtFreeze[id] ?? 0) &&
          !lowered.contains((month, id))) {
        continue;
      }
      final unpaid = <String, int>{};
      for (final line in category.lines) {
        final name = line.line.name;
        unpaid[name] = (unpaid[name] ?? 0) + line.unpaidMinor;
      }
      for (final MapEntry(key: name, value: owed) in unpaid.entries) {
        final carried = [
          for (final arrear in frozen.carriedArrears)
            if (arrear.categoryId == id && arrear.name == name) arrear,
        ];
        var over = carried.fold(0, (sum, a) => sum + a.amountMinor) - owed;
        // Payments fill the earliest bills first, so the earliest arrears go
        // first.
        for (final arrear in carried) {
          if (over <= 0) break;
          final cut = arrear.amountMinor < over ? arrear.amountMinor : over;
          over -= cut;
          if (cut == arrear.amountMinor) {
            await plan.deleteBudgetItem(arrear.id!);
          } else {
            await plan.saveBudgetItem(
              BudgetItem(
                id: arrear.id,
                month: arrear.month,
                name: arrear.name,
                categoryId: arrear.categoryId,
                amountMinor: arrear.amountMinor - cut,
                kind: arrear.kind,
                isPaid: arrear.isPaid,
              ),
            );
          }
          lowered.add((month.next, id));
        }
      }
    }
  }
  return lowered.isNotEmpty;
}
