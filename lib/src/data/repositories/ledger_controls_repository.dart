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

  /// Keeps [choice] for [gap] in [currency], with [reason]. The answer
  /// belongs to the gap's journal item, the transaction whose balance the
  /// gap is in ([BalanceGap.to], audit B13): a second answer for it
  /// updates the item, never adds one, and a message found later inside
  /// the window leaves the answer with the part that ends at it.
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
    final row = ReconciliationExceptionsCompanion(
      accountId: Value(gap.accountId),
      periodStart: Value(gap.from.occurredAt),
      periodEnd: Value(gap.to.occurredAt),
      expectedMinor: Value(gap.expectedMinor),
      actualMinor: Value(gap.reportedMinor),
      gapMinor: Value(gap.gapMinor),
      currency: Value(currency),
      status: Value(switch (choice) {
        ExceptionChoice.stillWaiting => 'open',
        ExceptionChoice.ignored => 'written_off',
      }),
      reason: Value(clean),
      resolvedAt: Value(choice == ExceptionChoice.ignored ? at : null),
      checkpointId: Value(_checkpointOf(gap)),
      observationId: Value(gap.to.enquiryObservationId),
    );
    final t = _db.reconciliationExceptions;
    await _db.transaction(() async {
      final kept = await _keptFor(gap);
      if (kept != null) {
        // The same window under another item would break its uniqueness.
        await (_db.delete(t)..where(
              (e) =>
                  e.id.equals(kept.id).not() &
                  e.accountId.equals(gap.accountId) &
                  e.periodStart.equals(gap.from.occurredAt) &
                  e.periodEnd.equals(gap.to.occurredAt),
            ))
            .go();
        await (_db.update(t)..where((e) => e.id.equals(kept.id))).write(row);
        return;
      }
      await _db.into(t).insert(row.copyWith(foundAt: Value(at)));
    });
  }

  /// Links transaction [transactionId], added by the person for [gap]
  /// (Add what's missing), to the gap's item (audit B8): the row says what
  /// answered it. An answer already kept for the item keeps its status and
  /// reason, so taking the entry back leaves it as it was; without one the
  /// item reads as explained by the entry.
  Future<void> linkAdded(
    BalanceGap gap, {
    required String currency,
    required int transactionId,
    required DateTime at,
  }) {
    final t = _db.reconciliationExceptions;
    return _db.transaction(() async {
      final kept = await _keptFor(gap);
      if (kept != null) {
        await (_db.update(t)..where((e) => e.id.equals(kept.id))).write(
          ReconciliationExceptionsCompanion(
            resolutionTransactionId: Value(transactionId),
            checkpointId: Value(_checkpointOf(gap)),
            observationId: Value(gap.to.enquiryObservationId),
          ),
        );
        return;
      }
      await _db
          .into(t)
          .insert(
            ReconciliationExceptionsCompanion.insert(
              accountId: gap.accountId,
              foundAt: at,
              periodStart: gap.from.occurredAt,
              periodEnd: gap.to.occurredAt,
              expectedMinor: gap.expectedMinor,
              actualMinor: gap.reportedMinor,
              gapMinor: gap.gapMinor,
              currency: currency,
              status: const Value('explained'),
              resolutionTransactionId: Value(transactionId),
              resolvedAt: Value(at),
              checkpointId: Value(_checkpointOf(gap)),
              observationId: Value(gap.to.enquiryObservationId),
            ),
          );
    });
  }

  /// The person's answer for [gap] ("still waiting" or "ignore"), or null.
  /// An item only explained by an entry added for it is no such answer.
  Future<ReconciliationException?> exceptionFor(BalanceGap gap) async {
    final kept = await _keptFor(gap);
    return kept?.status == 'explained' ? null : kept;
  }

  /// The row kept for [gap], whatever it says: the one for its journal
  /// item, or one kept for its window before answers had an item.
  Future<ReconciliationException?> _keptFor(BalanceGap gap) async {
    final t = _db.reconciliationExceptions;
    // A gap closing on a kept enquiry is kept by the enquiry (L-4, D-19).
    final enquiry = gap.to.enquiryObservationId;
    final byItem =
        await (_db.select(t)
              ..where(
                (e) => enquiry == null
                    ? e.checkpointId.equals(gap.to.id)
                    : e.observationId.equals(enquiry),
              )
              ..orderBy([(e) => OrderingTerm.desc(e.id)])
              ..limit(1))
            .getSingleOrNull();
    if (byItem != null) return byItem;
    return (_db.select(t)..where(
          (e) =>
              e.checkpointId.isNull() &
              e.observationId.isNull() &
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

/// The transaction [gap] closes on, or null for a gap closing on a kept
/// balance enquiry, which has none (L-4, D-19).
int? _checkpointOf(BalanceGap gap) => gap.to.isEnquiry ? null : gap.to.id;
