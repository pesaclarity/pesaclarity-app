import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/plan_payments_repository.dart';
import '../../../data/repositories/plan_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/plan/upcoming_bills.dart';
import '../../../domain/time/calendar.dart';

/// Unpaid bills due in the next two weeks, for Coming up on Home.
final upcomingBillsProvider = FutureProvider<List<UpcomingBill>>((ref) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final month = today.yearMonth;
  final plans = ref.watch(planRepositoryProvider);
  final entries = await ref
      .watch(transactionsRepositoryProvider)
      .categoryEntries(from: month.startInstant, to: month.next.endInstant);
  final thisMonth = await plans.monthPlan(month);
  final nextMonth = await plans.monthPlan(month.next);
  final payments = ref.watch(planPaymentsRepositoryProvider);
  return upcomingBills(
    thisMonth: thisMonth,
    nextMonth: nextMonth,
    entries: entries,
    today: today,
    // A bill marked paid is not coming up.
    markedPaidMinor: {
      month: await payments.markedPaidMinor(thisMonth),
      month.next: await payments.markedPaidMinor(nextMonth),
    },
  );
});
