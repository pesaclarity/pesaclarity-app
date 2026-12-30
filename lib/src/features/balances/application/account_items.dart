import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/account_items.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/ledger/account_item.dart';
import 'fuliza_still_owed.dart';

/// The open space's accounts' open items (SS-1), oldest first.
final accountItemsProvider = FutureProvider<List<AccountItem>>((ref) {
  ref.watch(ledgerChangesProvider);
  return openAccountItems(ref.watch(appDatabaseProvider));
});

/// "The statement is right" (or, for Fuliza, "The records are right") for
/// [item]: resolved as the person's correction; no balance changes. For
/// Fuliza it also counts as "Yes, still owed" for what the records show,
/// so the question does not come straight back.
Future<void> acceptStatementFor(ProviderContainer c, AccountItem item) async {
  final now = c.read(clockProvider)();
  await acceptStatement(c.read(appDatabaseProvider), item.id, now);
  if (item.fuliza && item.statedMinor != null) {
    await keepStillOwedAnswer(
      c.read(appSettingsRepositoryProvider),
      accountId: item.accountId,
      owedMinor: item.statedMinor!,
      at: now,
    );
    c.invalidate(fulizaStillOwedAllProvider);
  }
  c.invalidate(accountItemsProvider);
}
