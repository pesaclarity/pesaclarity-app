import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/database/app_database.dart';

import '../../../data/repositories/fuliza_tracking.dart' as fuliza;
import '../../../data/repositories/system_category_use.dart';
import '../../../domain/categories/system_categories.dart';
import '../../../domain/categories/system_visibility.dart';
import '../../tax/application/tax_providers.dart';
import 'payee_providers.dart';

/// System categories hidden for now (`systemCategoryHidden`): left out of
/// pickers and the Categories list until a record uses them or their
/// feature is on. Accounting never reads this.
final hiddenSystemCategoryIdsProvider = Provider<Set<int>>((ref) {
  final all = ref.watch(categoriesProvider).value ?? const <Category>[];
  final usage = ref.watch(categoryUsageProvider).value ?? const {};
  final use = SystemCategoryUse(
    usedIds: {
      for (final MapEntry(:key, :value) in usage.entries)
        if (value > 0) key,
    },
    fulizaShown: ref.watch(fuliza.fulizaTrackingProvider).value?.shown ?? false,
    hasLoans: ref.watch(hasLoansProvider).value ?? false,
    taxOn: ref.watch(taxAppliesProvider),
  );
  return {
    for (final c in all)
      if (systemCategoryHidden(id: c.id, key: c.key, type: c.type, use: use))
        c.id,
  };
});

/// Ids of system categories (SC-3), shown in the Categories list's
/// collapsed System group.
final systemCategoryIdsProvider = Provider<Set<int>>(
  (ref) => {
    for (final c in ref.watch(categoriesProvider).value ?? const <Category>[])
      if (c.isSystem || isSystemCategory(c.key, c.type)) c.id,
  },
);
