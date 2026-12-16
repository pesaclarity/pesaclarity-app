import 'category_info.dart';

/// Why a category change was refused.
class CategoryChangeRefused implements Exception {
  const CategoryChangeRefused(this.reason);

  final String reason;

  @override
  String toString() => 'CategoryChangeRefused: $reason';
}

/// What a merge would move, for its preview.
class MergePreview {
  const MergePreview({
    required this.transactions,
    required this.payees,
    required this.budgetLines,
    required this.budgetedMinor,
  });

  final int transactions;
  final int payees;
  final int budgetLines;
  final int budgetedMinor;
}

/// Categories in the person's order: by position, then by name (or by
/// when they were made, with [byId]) for those never placed.
List<CategoryInfo> inOrder(Iterable<CategoryInfo> all, {bool byId = false}) =>
    [...all]..sort((a, b) {
      final pa = a.position, pb = b.position;
      if (pa != null && pb != null && pa != pb) return pa.compareTo(pb);
      if (pa != null && pb == null) return -1;
      if (pa == null && pb != null) return 1;
      return byId
          ? a.id.compareTo(b.id)
          : a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
