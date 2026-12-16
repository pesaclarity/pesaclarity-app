import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/app_database.dart';
import '../../../data/repositories/priorities_repository.dart';
import '../../../domain/priorities/spending_priorities.dart';
import '../../../domain/time/calendar.dart';
import '../../categoriser/application/categoriser_providers.dart';

/// Expense categories a priority can be set on: not archived, by name.
final priorityCategoriesProvider = Provider<List<({int id, String name})>>(
  (ref) => [
    for (final c in ref.watch(categoryListProvider).value ?? <Category>[])
      if (c.type == CategoryType.expense && c.archivedAt == null)
        (id: c.id, name: c.name),
  ]..sort((a, b) => a.name.compareTo(b.name)),
);

/// Category priorities as stored, by category id.
final categoryPrioritiesProvider = StreamProvider<Map<int, SpendingPriority>>(
  (ref) => ref
      .watch(prioritiesRepositoryProvider)
      .watchAll()
      .map(
        (rows) => {
          for (final r in rows)
            if (r.targetKind == PriorityTarget.category.name)
              r.targetId: SpendingPriority.values.byName(r.priority),
        },
      ),
);

/// Sets or clears [categoryId]'s priority. With [past] off the rule applies
/// from today; it never rewrites a transaction.
Future<void> setCategoryPriority(
  WidgetRef ref,
  int categoryId,
  SpendingPriority? priority, {
  required bool past,
}) {
  final now = ref.read(clockProvider)();
  return ref
      .read(prioritiesRepositoryProvider)
      .set(
        PriorityTarget.category,
        categoryId,
        priority,
        at: now,
        effectiveFrom: past ? null : CalendarDate.local(now).startInstant,
      );
}
