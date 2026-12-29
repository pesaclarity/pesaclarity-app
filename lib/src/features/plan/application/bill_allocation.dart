import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../data/repositories/bill_allocations_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/plan/bill_placements.dart';
import '../../../domain/plan/month_plan.dart';
import '../../../domain/time/calendar.dart';
import 'plan_providers.dart';

/// One bill a payment can be placed on, in "Which bills?" (Phase 1, S3):
/// what it still owes not counting this payment, and what this payment
/// already pays of it.
class BillChoice {
  const BillChoice({
    required this.bill,
    required this.name,
    required this.month,
    required this.due,
    required this.owedMinor,
    required this.placedMinor,
  });

  final BillRef bill;
  final String name;
  final YearMonth month;
  final CalendarDate? due;

  /// What the bill still owes before this payment.
  final int owedMinor;

  /// What this payment already pays of it.
  final int placedMinor;
}

/// A payment and the bills of its category it can be placed on: this
/// month's and next month's, so rent paid early can pay next month (SB-9).
class BillChoices {
  const BillChoices({required this.entry, required this.bills});

  final LedgerEntry entry;
  final List<BillChoice> bills;

  /// What to fill in: what is already placed, or, with nothing placed and
  /// exactly one bill owing, as much of the payment as that bill owes.
  Map<BillRef, int> get prefill {
    final placed = {
      for (final b in bills)
        if (b.placedMinor > 0) b.bill: b.placedMinor,
    };
    if (placed.isNotEmpty) return placed;
    final owing = bills.where((b) => b.owedMinor > 0).toList();
    if (owing.length != 1) return const {};
    final only = owing.single;
    final amount = entry.amountMinor < only.owedMinor
        ? entry.amountMinor
        : only.owedMinor;
    return {only.bill: amount};
  }
}

/// The payment [key] (its transaction id and when it happened) with the
/// bills it can pay. Null when it cannot pay a bill: money in, another
/// currency, no category, a split payment, or none found.
final billChoicesProvider =
    FutureProvider.family<BillChoices?, (int, DateTime)>((ref, key) async {
      ref.watch(ledgerChangesProvider);
      final (id, at) = key;
      final month = YearMonth.local(at);
      final found = [
        for (final e
            in await ref
                .watch(transactionsRepositoryProvider)
                .categoryEntries(
                  from: month.startInstant,
                  to: month.endInstant,
                ))
          if (e.id == id) e,
      ];
      // A split payment is read as its parts: it is placed part by part
      // from Plan, not as one payment.
      if (found.length != 1) return null;
      final entry = found.single;
      if (!entry.isOutflow ||
          entry.categoryId == null ||
          entry.currency != BaseCurrency.code) {
        return null;
      }
      final placed = await ref
          .watch(billAllocationsRepositoryProvider)
          .placedBy(id);
      final bills = <BillChoice>[];
      for (final m in [month, month.next]) {
        final view = await ref.watch(planViewProvider(m).future);
        if (view.isClosed) continue;
        for (final c in view.review.categories) {
          if (c.categoryId != entry.categoryId) continue;
          for (final l in c.lines) {
            final bill = billOf(l.line);
            if (bill == null) continue;
            final mine = placed[bill] ?? 0;
            final owed = l.line.amountMinor - (l.paidMinor - mine);
            bills.add(
              BillChoice(
                bill: bill,
                name: l.line.billName ?? l.line.name,
                month: m,
                due: l.line.dueDate,
                owedMinor: owed < 0 ? 0 : owed,
                placedMinor: mine,
              ),
            );
          }
        }
      }
      // Next month's bills only once this month's are offered, and only
      // those not paid already.
      return BillChoices(
        entry: entry,
        bills: [
          for (final b in bills)
            if (b.month == month || b.owedMinor > 0 || b.placedMinor > 0) b,
        ],
      );
    });

/// The payments in [key] (a month and a category) not yet placed in full,
/// earliest first: what "to place" in Plan lists.
final paymentsToPlaceProvider =
    FutureProvider.family<List<LedgerEntry>, (YearMonth, int)>((
      ref,
      key,
    ) async {
      ref.watch(ledgerChangesProvider);
      final (month, categoryId) = key;
      final entries = await ref
          .watch(transactionsRepositoryProvider)
          .categoryEntries(from: month.startInstant, to: month.endInstant);
      final placed = await ref
          .watch(billAllocationsRepositoryProvider)
          .placements();
      final counts = <int, int>{};
      for (final e in entries) {
        counts[e.id] = (counts[e.id] ?? 0) + 1;
      }
      return [
        for (final e in entries)
          if (counts[e.id] == 1 &&
              e.categoryId == categoryId &&
              e.isOutflow &&
              e.currency == BaseCurrency.code &&
              month.contains(e.date) &&
              (placed.fromEntries[e.id] ?? 0) < e.amountMinor)
            e,
      ]..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
    });

/// Saves which bills transaction [id] paid, replacing what it paid before,
/// and reloads Plan.
Future<void> placeOnBills(
  WidgetRef ref,
  int id,
  Map<BillRef, int> amounts,
) async {
  await ref.read(billAllocationsRepositoryProvider).place(id, {
    for (final MapEntry(:key, :value) in amounts.entries)
      if (value > 0) key: value,
  });
  refreshPlan(ref);
}
