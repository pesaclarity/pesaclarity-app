import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/ledger/income_reclassification.dart';
import '../../../domain/time/calendar.dart';

/// How many months back the income explanation looks.
const incomeExplanationMonths = 12;

/// Why Personal income changed after version 66 (audit N03): each month's
/// income before and after, and the unfiled money in that waits for the
/// person to say what it was. Read only; nothing is rewritten.
final incomeReclassificationProvider = FutureProvider<IncomeReclassification>((
  ref,
) async {
  ref.watch(ledgerChangesProvider);
  final today = CalendarDate.local(ref.watch(clockProvider)());
  final from = today.yearMonth.addMonths(1 - incomeExplanationMonths);
  final entries = await ref
      .watch(transactionsRepositoryProvider)
      .categoryEntries(
        from: from.startInstant,
        to: today.addDays(1).startInstant,
      );
  return IncomeReclassification.of(entries);
});
