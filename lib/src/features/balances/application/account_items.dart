import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/account_items.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/ledger/account_item.dart';

/// The open space's accounts' open items (SS-1), oldest first.
final accountItemsProvider = FutureProvider<List<AccountItem>>((ref) {
  ref.watch(ledgerChangesProvider);
  return openAccountItems(ref.watch(appDatabaseProvider));
});

/// "The statement is right" for [item]: resolved as the person's
/// correction; no balance changes.
Future<void> acceptStatementFor(ProviderContainer c, AccountItem item) async {
  await acceptStatement(
    c.read(appDatabaseProvider),
    item.id,
    c.read(clockProvider)(),
  );
  c.invalidate(accountItemsProvider);
}
