import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/database/database_providers.dart';
import '../../../data/repositories/account_items.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/fuliza_tracking.dart';
import '../../../data/repositories/journal_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/ledger/balances.dart';
import '../../../domain/time/calendar.dart';
import 'account_items.dart';

/// Fuliza owed on one M-Pesa line that nothing has backed lately (audit
/// FZ-1, FZ-2): no Fuliza message on that line for three months, or a
/// balance typed above zero since its last one. It still counts, as a debt
/// does not end because its messages stopped or the wallet holds money, so
/// the person is asked whether it is still owed. Each line on its own.
class FulizaStillOwed {
  const FulizaStillOwed({
    required this.accountId,
    required this.owedMinor,
    required this.lastSeen,
    this.accountName,
    this.afterTypedBalance = false,
    this.afterUnread = false,
  });

  /// The M-Pesa account it is owed on.
  final int accountId;
  final int owedMinor;

  /// The day of the line's latest Fuliza message, or null with none.
  final CalendarDate? lastSeen;

  /// The line's name, when the person has more than one line owing.
  final String? accountName;

  /// Asked because a balance was typed above zero since the last message
  /// (FZ-2), not because its messages stopped.
  final bool afterTypedBalance;

  /// Asked because a message naming Fuliza came since the last one read
  /// and no reader read it (Phase 3, R-2): it may have repaid or changed
  /// what is owed, so the question comes at once.
  final bool afterUnread;
}

/// Where each line's last "Yes, still owed" is kept: the amount and when,
/// by account id. The question comes back when what is owed changes, or
/// after [fulizaStillOwedAgainDays].
const fulizaStillOwedKey = 'fuliza.stillOwed';

/// How long "Yes, still owed" quiets the question.
const fulizaStillOwedAgainDays = 90;

/// Each line's kept answer. An answer kept before lines had their own
/// (one amount and day for the space) stands for a line owing that amount.
Map<String, Object?> _answerFor(Map<String, Object?>? kept, int accountId) {
  final byAccount = kept?['byAccount'];
  if (byAccount is Map) {
    final one = byAccount['$accountId'];
    return one is Map ? one.cast<String, Object?>() : const {};
  }
  return kept ?? const {};
}

/// Keeps "Yes, still owed" for [accountId]: [owedMinor] at [at].
Future<void> keepStillOwedAnswer(
  AppSettingsRepository settings, {
  required int accountId,
  required int owedMinor,
  required DateTime at,
}) async {
  final kept = await settings.readJson(fulizaStillOwedKey);
  final byAccount = kept?['byAccount'];
  await settings.writeJson(fulizaStillOwedKey, {
    'byAccount': {
      if (byAccount is Map) ...byAccount.cast<String, Object?>(),
      '$accountId': {
        'owedMinor': owedMinor,
        'at': at.toUtc().toIso8601String(),
      },
    },
  });
}

/// Every open "Still owed?" question, one per M-Pesa line: none for a line
/// with a Fuliza message in the last three months (one that printed what
/// is owed counts), no balance typed above zero since and no unread
/// message naming Fuliza since, for a line owing nothing, or after the
/// person said the same amount is still owed.
final fulizaStillOwedAllProvider = FutureProvider<List<FulizaStillOwed>>((
  ref,
) async {
  ref.watch(ledgerChangesProvider);
  final db = ref.watch(appDatabaseProvider);
  final now = ref.watch(clockProvider)();
  // Quiet for three months before today and before the newest record, as
  // a phone that has not read messages for a while has not seen them.
  final newestRecord = await newestRecordAt(db) ?? now;
  final recent = fulizaRecentSince(
    newestRecord.isBefore(now) ? newestRecord : now,
  );
  final accounts = [
    for (final a in await ref.watch(accountsRepositoryProvider).openings())
      if (a.canOweFuliza) a,
  ];
  // Which lines may be asked about, before the journal is read: never a
  // Fuliza message, or a recent one and no balance typed since, and there
  // is nothing to ask.
  final maybe =
      <
        ({AccountOpening account, DateTime last, bool typed, DateTime? unread})
      >[];
  for (final a in accounts) {
    final last = await lastFulizaAt(db, accountId: a.id);
    if (last == null) continue;
    final typed = await lastTypedBalanceAt(db, a.id);
    final afterTyped = typed != null && typed.isAfter(last);
    final unread = await lastUnreadFulizaAt(db, a.id);
    final afterUnread = unread != null && unread.isAfter(last);
    if (!last.isBefore(recent) && !afterTyped && !afterUnread) continue;
    maybe.add((
      account: a,
      last: last,
      typed: afterTyped,
      unread: afterUnread ? unread : null,
    ));
  }
  if (maybe.isEmpty) return const [];
  final at = CalendarDate.local(now).addDays(1).startInstant;
  final journal = await readJournal(ref);
  final names = {
    for (final a in await ref.watch(accountsRepositoryProvider).all())
      a.id: a.name,
  };
  final kept = await ref
      .watch(appSettingsRepositoryProvider)
      .readJson(fulizaStillOwedKey);
  final asked = <FulizaStillOwed>[];
  for (final m in maybe) {
    final owed = journal.fulizaOwedCountedAt(m.account, at: at);
    if (owed <= 0) continue;
    // Answered with a different amount: its open item asks instead.
    if (await openFulizaItemId(db, m.account.id) != null) continue;
    final answer = _answerFor(kept, m.account.id);
    final answeredAt = DateTime.tryParse('${answer['at']}');
    if (answer['owedMinor'] == owed &&
        answeredAt != null &&
        now.difference(answeredAt).inDays < fulizaStillOwedAgainDays &&
        // An unread message since the answer asks again.
        !(m.unread?.isAfter(answeredAt) ?? false)) {
      continue;
    }
    asked.add(
      FulizaStillOwed(
        accountId: m.account.id,
        owedMinor: owed,
        lastSeen: CalendarDate.local(m.last),
        accountName: names[m.account.id],
        afterTypedBalance: m.typed,
        afterUnread: m.unread != null,
      ),
    );
  }
  // A line is named only when more than one is asked about.
  return asked.length < 2
      ? [
          for (final q in asked)
            FulizaStillOwed(
              accountId: q.accountId,
              owedMinor: q.owedMinor,
              lastSeen: q.lastSeen,
              afterTypedBalance: q.afterTypedBalance,
              afterUnread: q.afterUnread,
            ),
        ]
      : asked;
});

/// The first open "Still owed?" question, or null.
final fulizaStillOwedProvider = FutureProvider<FulizaStillOwed?>(
  (ref) async =>
      (await ref.watch(fulizaStillOwedAllProvider.future)).firstOrNull,
);

/// "Yes, still owed": keeps the answer, so the question waits until what is
/// owed changes or [fulizaStillOwedAgainDays] pass. Nothing in the books
/// changes.
Future<void> confirmFulizaStillOwed(
  ProviderContainer c,
  FulizaStillOwed q,
) async {
  await keepStillOwedAnswer(
    c.read(appSettingsRepositoryProvider),
    accountId: q.accountId,
    owedMinor: q.owedMinor,
    at: c.read(clockProvider)(),
  );
  c.invalidate(fulizaStillOwedAllProvider);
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
    ..invalidate(fulizaStillOwedAllProvider)
    ..invalidate(accountItemsProvider);
}
