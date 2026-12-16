import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/priorities/spending_priorities.dart';
import '../database/app_database.dart';
import '../database/database_providers.dart';

/// Spending priority rules (version 92, SC-6). One row per target; read at
/// read time, so changing a rule never rewrites a transaction.
class PrioritiesRepository {
  PrioritiesRepository(this._db);

  final AppDatabase _db;

  Future<List<PriorityRule>> all() async => [
    for (final r in await _db.select(_db.spendingPriorities).get())
      PriorityRule(
        target: PriorityTarget.values.byName(r.targetKind),
        targetId: r.targetId,
        partPosition: r.partPosition,
        priority: SpendingPriority.values.byName(r.priority),
        effectiveFrom: r.effectiveFrom,
      ),
  ];

  Stream<List<SpendingPriorityRow>> watchAll() =>
      _db.select(_db.spendingPriorities).watch();

  /// Sets [target]'s priority, or clears it with null. [effectiveFrom] null
  /// applies to all time (after the person confirmed the preview).
  Future<void> set(
    PriorityTarget target,
    int targetId,
    SpendingPriority? priority, {
    required DateTime at,
    DateTime? effectiveFrom,
    int? partPosition,
  }) => _db.transaction(() async {
    final where = _db.delete(_db.spendingPriorities)
      ..where(
        (r) =>
            r.targetKind.equals(target.name) &
            r.targetId.equals(targetId) &
            (partPosition == null
                ? r.partPosition.isNull()
                : r.partPosition.equals(partPosition)),
      );
    await where.go();
    if (priority == null) return;
    await _db
        .into(_db.spendingPriorities)
        .insert(
          SpendingPrioritiesCompanion.insert(
            targetKind: target.name,
            targetId: targetId,
            partPosition: Value(partPosition),
            priority: priority.name,
            effectiveFrom: Value(effectiveFrom),
            updatedAt: at,
          ),
        );
  });
}

final prioritiesRepositoryProvider = Provider<PrioritiesRepository>(
  (ref) => PrioritiesRepository(ref.watch(appDatabaseProvider)),
);
