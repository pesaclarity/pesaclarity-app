import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/ledger/balance_check.dart';
import '../../domain/ledger/period_close.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';

/// Reconciliation exceptions and period closes (schema 81).
class LedgerControlsRepository {
  LedgerControlsRepository(this._db);

  final AppDatabase _db;

  /// Keeps [choice] for [gap] in [currency], with [reason]. A second
  /// answer for the same window updates the item, never adds one.
  Future<void> keepException(
    BalanceGap gap, {
    required String currency,
    required ExceptionChoice choice,
    required String reason,
    required DateTime at,
  }) async {
    final clean = reason.trim();
    if (clean.isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'is empty');
    }
    final row = ReconciliationExceptionsCompanion.insert(
      accountId: gap.accountId,
      foundAt: at,
      periodStart: gap.from.occurredAt,
      periodEnd: gap.to.occurredAt,
      expectedMinor: gap.expectedMinor,
      actualMinor: gap.reportedMinor,
      gapMinor: gap.gapMinor,
      currency: currency,
      status: Value(switch (choice) {
        ExceptionChoice.stillWaiting => 'open',
        ExceptionChoice.ignored => 'written_off',
      }),
      reason: Value(clean),
      resolvedAt: Value(choice == ExceptionChoice.ignored ? at : null),
    );
    await _db
        .into(_db.reconciliationExceptions)
        .insert(
          row,
          onConflict: DoUpdate(
            (_) => ReconciliationExceptionsCompanion(
              expectedMinor: row.expectedMinor,
              actualMinor: row.actualMinor,
              gapMinor: row.gapMinor,
              status: row.status,
              reason: row.reason,
              resolvedAt: row.resolvedAt,
            ),
            target: [
              _db.reconciliationExceptions.accountId,
              _db.reconciliationExceptions.periodStart,
              _db.reconciliationExceptions.periodEnd,
            ],
          ),
        );
  }

  /// The kept answer for [gap], or null.
  Future<ReconciliationException?> exceptionFor(BalanceGap gap) {
    final t = _db.reconciliationExceptions;
    return (_db.select(t)..where(
          (e) =>
              e.accountId.equals(gap.accountId) &
              e.periodStart.equals(gap.from.occurredAt) &
              e.periodEnd.equals(gap.to.occurredAt),
        ))
        .getSingleOrNull();
  }

  /// Every kept answer.
  Future<List<ReconciliationException>> exceptions() =>
      _db.select(_db.reconciliationExceptions).get();

  /// Closes [period] with [totals] kept as its snapshot. A month closes
  /// once; closing it again is refused.
  Future<void> closePeriod(
    String period, {
    required Map<String, int> totals,
    required DateTime at,
    String? reason,
  }) async {
    if (!RegExp(r'^\d{4}-\d{2}$').hasMatch(period)) {
      throw ArgumentError.value(period, 'period', 'is not YYYY-MM');
    }
    await _db
        .into(_db.periodCloses)
        .insert(
          PeriodClosesCompanion.insert(
            period: period,
            closedAt: at,
            closedBy: const Value('This phone'),
            reason: Value(reason),
            snapshotJson: jsonEncode(totals),
          ),
        );
  }

  /// The months closed and not reopened.
  Future<ClosedPeriods> closed() async => ClosedPeriods({
    for (final c in await (_db.select(
      _db.periodCloses,
    )..where((c) => c.reopenedAt.isNull())).get())
      c.period,
  });

  /// [period]'s totals as kept when it closed, or null when it is open.
  Future<Map<String, int>?> snapshot(String period) async {
    final row =
        await (_db.select(_db.periodCloses)
              ..where((c) => c.period.equals(period) & c.reopenedAt.isNull()))
            .getSingleOrNull();
    if (row == null) return null;
    return (jsonDecode(row.snapshotJson) as Map).map(
      (k, v) => MapEntry(k as String, v as int),
    );
  }
}

final ledgerControlsRepositoryProvider = Provider<LedgerControlsRepository>(
  (ref) => LedgerControlsRepository(ref.watch(appDatabaseProvider)),
);
