import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/plan/bill_placements.dart';
import '../../domain/time/calendar.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';

/// Payments placed on bills (Phase 1, S3; screen 6 "Which bills?").
///
/// A payment can cover several bills and a bill can take several
/// payments, in any month. Placing a payment again replaces what it
/// placed before; the old rows are kept, undone, never deleted.
class BillAllocationsRepository {
  BillAllocationsRepository(this._db, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase _db;
  final DateTime Function() _clock;

  /// Places [amounts] of payment [transactionId] on bills, in place of
  /// what it placed before. Amounts of zero place nothing. Refused when
  /// the payment is not money out, or [amounts] add up to more than it.
  Future<void> place(int transactionId, Map<BillRef, int> amounts) =>
      _db.transaction(() async {
        final t = await (_db.select(
          _db.transactions,
        )..where((t) => t.id.equals(transactionId))).getSingleOrNull();
        if (t == null) throw StateError('No transaction $transactionId');
        if (t.direction != TransactionDirection.outflow) {
          throw ArgumentError('Only money out pays a bill');
        }
        var total = 0;
        for (final a in amounts.values) {
          if (a < 0) throw ArgumentError.value(a, 'amounts', 'below zero');
          total += a;
        }
        if (total > t.amountMinor) {
          throw ArgumentError.value(total, 'amounts', 'more than the payment');
        }
        final now = _clock();
        await (_db.update(_db.billAllocations)..where(
              (a) =>
                  a.transactionId.equals(transactionId) & a.undoneAt.isNull(),
            ))
            .write(BillAllocationsCompanion(undoneAt: Value(now)));
        for (final MapEntry(key: bill, value: amount) in amounts.entries) {
          if (amount == 0) continue;
          await _db
              .into(_db.billAllocations)
              .insert(
                BillAllocationsCompanion.insert(
                  transactionId: transactionId,
                  recurringId: Value(bill.recurringId),
                  dueOn: Value(bill.dueOn?.startInstant),
                  budgetItemId: Value(bill.budgetItemId),
                  amountMinor: amount,
                  currency: t.currency,
                  createdAt: now,
                ),
              );
        }
      });

  /// What payment [transactionId] has placed on each bill now.
  Future<Map<BillRef, int>> placedBy(int transactionId) async => {
    for (final a
        in await (_db.select(_db.billAllocations)..where(
              (a) =>
                  a.transactionId.equals(transactionId) & a.undoneAt.isNull(),
            ))
            .get())
      _refOf(a): a.amountMinor,
  };

  /// Every placement in force.
  Future<BillPlacements> placements() async {
    final by = <int, Map<BillRef, int>>{};
    for (final a in await (_db.select(
      _db.billAllocations,
    )..where((a) => a.undoneAt.isNull())).get()) {
      final bills = by[a.transactionId] ??= {};
      final bill = _refOf(a);
      bills[bill] = (bills[bill] ?? 0) + a.amountMinor;
    }
    return BillPlacements(byEntry: by);
  }

  static BillRef _refOf(BillAllocation a) => a.recurringId == null
      ? BillRef.item(a.budgetItemId!)
      : BillRef.recurring(a.recurringId!, CalendarDate.local(a.dueOn!));
}

final billAllocationsRepositoryProvider = Provider<BillAllocationsRepository>(
  (ref) => BillAllocationsRepository(ref.watch(appDatabaseProvider)),
);
