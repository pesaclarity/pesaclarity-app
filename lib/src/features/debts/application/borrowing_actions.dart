import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/borrowing_items.dart' as items;
import '../../../domain/enums.dart';
import '../../goals/application/goals_overview_provider.dart';
import 'debts_overview_provider.dart';

// The answers to "Is this one of your debts?" (Phase 1, NW-1), each kept
// and followed by Debts, Goals and net worth at once.

void _refresh(ProviderContainer container) {
  container
    ..invalidate(debtsOverviewProvider)
    ..invalidate(goalsOverviewProvider);
}

/// "It's [debtId]".
Future<void> borrowingIsDebt(
  ProviderContainer container,
  int transactionId,
  int debtId,
) async {
  await items.linkBorrowing(
    container.read(appDatabaseProvider),
    transactionId,
    debtId,
  );
  _refresh(container);
}

/// "A new debt", owed to [lender], of [type].
Future<void> borrowingIsNewDebt(
  ProviderContainer container,
  int transactionId, {
  required String lender,
  required DebtType type,
}) async {
  await items.newDebtFromBorrowing(
    container.read(appDatabaseProvider),
    transactionId,
    lender: lender,
    type: type,
  );
  _refresh(container);
}

/// "Not borrowed".
Future<void> borrowingNotBorrowed(
  ProviderContainer container,
  int transactionId,
) async {
  await items.markNotBorrowed(
    container.read(appDatabaseProvider),
    transactionId,
    container.read(clockProvider)(),
  );
  _refresh(container);
}

/// Undoes "Not borrowed": it is asked about again.
Future<void> borrowingAskAgain(
  ProviderContainer container,
  int transactionId,
) async {
  await items.askAgain(container.read(appDatabaseProvider), transactionId);
  _refresh(container);
}
