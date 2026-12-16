import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/category_controls_repository.dart';
import '../../../domain/time/calendar.dart';
import 'payee_providers.dart';

export '../../../domain/categories/category_changes.dart';

/// What merging a category away would move.
final mergePreviewProvider = FutureProvider.autoDispose
    .family<MergePreview, int>((ref, id) {
      ref.watch(categoriesProvider);
      return ref.watch(categoryControlsRepositoryProvider).mergePreview(id);
    });

/// What a category is budgeted this month, for the move sheet.
final budgetedThisMonthProvider = FutureProvider.autoDispose.family<int, int>((
  ref,
  id,
) {
  ref.watch(categoriesProvider);
  final month = YearMonth.local(ref.watch(clockProvider)());
  return ref
      .watch(categoryControlsRepositoryProvider)
      .budgetedMinor(id, month.key);
});

CategoryControlsRepository _repo(WidgetRef ref) =>
    ref.read(categoryControlsRepositoryProvider);

DateTime _now(WidgetRef ref) => ref.read(clockProvider)();

Future<void> archiveCategory(WidgetRef ref, int id) =>
    _repo(ref).archive(id, at: _now(ref));

Future<void> restoreCategory(WidgetRef ref, int id) => _repo(ref).restore(id);

Future<void> reorderCategories(WidgetRef ref, List<int> ids) =>
    _repo(ref).reorder(ids);

Future<void> moveCategory(WidgetRef ref, int id, int? parentId) =>
    _repo(ref).move(id, parentId);

/// Returns the merge id, for [undoCategoryMerge].
Future<int> mergeCategory(WidgetRef ref, int fromId, int intoId) =>
    _repo(ref).merge(fromId, intoId, at: _now(ref));

Future<void> undoCategoryMerge(WidgetRef ref, int mergeId) =>
    _repo(ref).undoMerge(mergeId, at: _now(ref));
