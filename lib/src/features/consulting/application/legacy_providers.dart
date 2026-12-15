import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/consulting_billing_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/consulting/billing/legacy_report.dart';

/// Invoices made before consulting billing, against the consulting ones
/// (doc 18 §11): linked and resolved, possible duplicates, legacy only.
final legacyReportProvider = FutureProvider<List<LegacyReportRow>>((ref) {
  ref.watch(ledgerChangesProvider);
  return ref.watch(consultingBillingRepositoryProvider).legacyReconciliation();
});

/// Records the person's resolution of a possible duplicate.
class LegacyActions {
  LegacyActions(this._ref);
  final Ref _ref;

  Future<void> resolve(
    int legacyId, {
    required int consultingId,
    required String resolution,
  }) async {
    await _ref
        .read(consultingBillingRepositoryProvider)
        .resolveDuplicate(
          legacyId,
          consultingId: consultingId,
          resolution: resolution,
        );
    _ref.invalidate(legacyReportProvider);
  }
}

final legacyActionsProvider = Provider<LegacyActions>(LegacyActions.new);
