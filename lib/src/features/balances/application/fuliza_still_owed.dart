import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/account_items.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/fuliza_tracking.dart';
import '../../../data/repositories/journal_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/time/calendar.dart';
import 'account_items.dart';

/// Fuliza owed that no message has backed for three months (audit FZ-1):
/// it still counts, as a debt does not end because its messages stopped,
/// so the person is asked whether it is still owed.
class FulizaStillOwed {
  const FulizaStillOwed({
    required this.accountId,
    required this.owedMinor,
    required this.lastSeen,
  });

  /// The M-Pesa account it is owed on.
  final int accountId;
  final int owedMinor;

  /// The day of the latest Fuliza message, or null with none.
  final CalendarDate? lastSeen;
}

/// Where the last "Yes, still owed" is kept: the amount and when. The
/// question comes back when what is owed changes, or after
/// [fulizaStillOwedAgainDays].
const fulizaStillOwedKey = 'fuliza.stillOwed';

/// How long "Yes, still owed" quiets the question.
const fulizaStillOwedAgainDays = 90;

/// The open "Still owed?" question, or null: none while a Fuliza message
/// from the last three months is in the records, while nothing is owed, or
/// after the person said the same amount is still owed.
final fulizaStillOwedProvider = FutureProvider<FulizaStillOwed?>((ref) async {
  ref.watch(ledgerChangesProvider);
  final tracking = await ref.watch(fulizaTrackingProvider.future);
  if (tracking.seen) return null;
  // Never a Fuliza message, or one in the last three months (one that
  // printed what is owed counts): nothing to ask, and the journal is not
  // read.
  final last = await lastFulizaAt(ref.watch(appDatabaseProvider));
  final now = ref.watch(clockProvider)();
  if (last == null || !last.isBefore(fulizaRecentSince(now))) return null;
  final at = CalendarDate.local(now).addDays(1).startInstant;
  final journal = await readJournal(ref);
  for (final account
      in await ref.watch(accountsRepositoryProvider).openings()) {
    if (!account.canOweFuliza) continue;
    final owed = journal.fulizaOwedCountedAt(account, at: at);
    if (owed <= 0) continue;
    // Answered with a different amount: its open item asks instead.
    if (await openFulizaItemId(ref.watch(appDatabaseProvider), account.id) !=
        null) {
      continue;
    }
    final answer = await ref
        .watch(appSettingsRepositoryProvider)
        .readJson(fulizaStillOwedKey);
    final answeredAt = DateTime.tryParse('${answer?['at']}');
    if (answer?['owedMinor'] == owed &&
        answeredAt != null &&
        now.difference(answeredAt).inDays < fulizaStillOwedAgainDays) {
      return null;
    }
    return FulizaStillOwed(
      accountId: account.id,
      owedMinor: owed,
      lastSeen: CalendarDate.local(last),
    );
  }
  return null;
});

/// "Yes, still owed": keeps the answer, so the question waits until what is
/// owed changes or [fulizaStillOwedAgainDays] pass. Nothing in the books
/// changes.
Future<void> confirmFulizaStillOwed(
  ProviderContainer c,
  FulizaStillOwed q,
) async {
  await c.read(appSettingsRepositoryProvider).writeJson(fulizaStillOwedKey, {
    'owedMinor': q.owedMinor,
    'at': c.read(clockProvider)().toUtc().toIso8601String(),
  });
  c.invalidate(fulizaStillOwedProvider);
}

/// "I owe a different amount": [saidMinor] is kept as an open item beside
/// what the records count (FZ-1). Owed still counts the records' figure
/// until a message explains the difference. The same amount as the records
/// is "Yes, still owed".
Future<void> reportFulizaOwed(
  ProviderContainer c,
  FulizaStillOwed q,
  int saidMinor,
) async {
  if (saidMinor == q.owedMinor) return confirmFulizaStillOwed(c, q);
  await addFulizaItem(
    c.read(appDatabaseProvider),
    accountId: q.accountId,
    owedMinor: q.owedMinor,
    saidMinor: saidMinor,
    at: c.read(clockProvider)(),
  );
  c
    ..invalidate(fulizaStillOwedProvider)
    ..invalidate(accountItemsProvider);
}
