import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/plan/month_plan.dart';
import '../../../domain/time/calendar.dart';
import 'plan_providers.dart';

/// The payments in [month] whose category, [categoryId], was only guessed
/// (audit SB-6), earliest first: money out in the base currency. A guess
/// never pays a bill on its own, so each waits for "Same payment?".
final guessedPaymentsProvider =
    FutureProvider.family<List<LedgerEntry>, (YearMonth, int)>((
      ref,
      key,
    ) async {
      ref.watch(ledgerChangesProvider);
      final (month, categoryId) = key;
      final entries = await ref
          .watch(transactionsRepositoryProvider)
          .categoryEntries(from: month.startInstant, to: month.endInstant);
      return [
        for (final e in entries)
          if (e.categoryIsAuto &&
              e.categoryId == categoryId &&
              e.isOutflow &&
              e.currency == BaseCurrency.code &&
              month.contains(e.date))
            e,
      ]..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    });

/// This month's bills that a guessed payment may have paid, for Things to
/// sort: each still owed, with its "Same payment?" open. Empty while Plan
/// loads and in a closed month.
final samePaymentLinesProvider = Provider<List<LineProgress>>((ref) {
  final view = ref.watch(planViewProvider(ref.watch(currentMonthProvider)));
  final shown = view.value;
  if (shown == null || shown.isClosed) return const [];
  return [
    for (final c in shown.review.categories)
      for (final l in c.lines)
        if (!l.isPaid && l.guessedMinor > 0 && l.line.categoryId != null) l,
  ];
});
