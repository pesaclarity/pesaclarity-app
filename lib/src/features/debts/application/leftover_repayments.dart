import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/debts_repository.dart';
import '../../../data/repositories/transactions_repository.dart';

/// Where the bills the person chose to keep are remembered.
const keptRepaymentsKey = 'plan.kept_leftover_repayments';

/// Repayment bills whose loan is gone and that the person has not chosen
/// to keep: Plan and Insights ask whether to remove each.
final leftoverRepaymentsProvider =
    FutureProvider<List<({int id, String name})>>((ref) async {
      // A bill or debt removed, added or changed shows at once.
      ref.watch(ledgerChangesProvider);
      final kept = await _kept(ref.watch(appSettingsRepositoryProvider));
      return [
        for (final b
            in await ref.watch(debtsRepositoryProvider).leftoverRepayments())
          if (!kept.contains(b.id)) b,
      ];
    });

Future<Set<int>> _kept(AppSettingsRepository settings) async {
  final ids = (await settings.readJson(keptRepaymentsKey))?['ids'];
  return {
    if (ids is List)
      for (final id in ids)
        if (id is int) id,
  };
}

/// What the card's buttons do.
class LeftoverRepaymentActions {
  LeftoverRepaymentActions(this._ref);

  final Ref _ref;

  /// Deletes the bill; the forecast, warnings and Plan follow the ledger.
  Future<void> remove(int billId) async {
    await _ref.read(debtsRepositoryProvider).removeLeftoverRepayment(billId);
    _ref.invalidate(leftoverRepaymentsProvider);
  }

  /// Keeps the bill and stops asking about it.
  Future<void> keep(int billId) async {
    final settings = _ref.read(appSettingsRepositoryProvider);
    final kept = await _kept(settings);
    await settings.writeJson(keptRepaymentsKey, {
      'ids': [...kept, billId],
    });
    _ref.invalidate(leftoverRepaymentsProvider);
  }
}

final leftoverRepaymentActionsProvider = Provider<LeftoverRepaymentActions>(
  LeftoverRepaymentActions.new,
);
