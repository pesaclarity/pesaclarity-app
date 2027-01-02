import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/clock.dart';
import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/app_settings_repository.dart';
import '../../../data/repositories/ledger_history.dart';
import '../../../data/repositories/skipped_items_repository.dart';
import '../../../data/repositories/transactions_repository.dart';
import '../../../domain/ledger/ledger_entry.dart';
import '../../../domain/ledger/ledger_role.dart';
import '../../../domain/ledger/message_twins.dart';
import 'sort_from_providers.dart';

export '../../../domain/review/skipped_item.dart';

/// Everything skipped, newest first.
final skippedItemsProvider = StreamProvider<List<SkippedItem>>(
  (ref) => ref.watch(skippedItemsRepositoryProvider).watchAll(),
);

/// The keys of everything skipped; empty while it loads.
final skippedKeysProvider = Provider<Set<String>>(
  (ref) => {
    for (final s
        in ref.watch(skippedItemsProvider).value ?? const <SkippedItem>[])
      s.key,
  },
);

/// One item to skip: its key and how the Deferred items list names it.
typedef ToSkip = ({String key, String title, String detail});

/// Skips [items] now. They leave the lists and counts that ask about
/// them; totals and Activity keep them.
Future<void> skipItems(WidgetRef ref, Iterable<ToSkip> items) => ref
    .read(skippedItemsRepositoryProvider)
    .skip(items, at: ref.read(clockProvider)());

/// Brings [keys] back to be sorted.
Future<void> unskipItems(WidgetRef ref, Iterable<String> keys) =>
    ref.read(skippedItemsRepositoryProvider).unskip(keys);

/// Why a row is in Not yet sorted.
enum UnsortedKind {
  /// Spending with no category.
  noCategory,

  /// Money in from someone not named yet.
  noName,
}

/// One row of Not yet sorted.
class UnsortedItem {
  const UnsortedItem(
    this.entry,
    this.kind, {
    this.duplicateOf,
    this.duplicateByCard = false,
  });

  final LedgerEntry entry;
  final UnsortedKind kind;

  /// Another row that looks like the same payment; such a pair is never
  /// skipped, only kept both or one removed.
  final int? duplicateOf;

  /// [duplicateOf] is a card payment in another currency and a debit close
  /// to it, not the same amount twice ([mayBeCardTwins]).
  final bool duplicateByCard;

  /// Who it was with, as the message printed it.
  String get name =>
      entry.payeeName ?? entry.counterpartyName ?? 'Someone not named';

  /// The key that groups rows "like this": the same name.
  String get likeKey => name.trim().toLowerCase();
}

/// The pairs of rows the person said were both real ("Keep both").
class KeptBothController extends AsyncNotifier<Set<String>> {
  static const settingsKey = 'review.keptBoth';

  @override
  Future<Set<String>> build() async {
    final json = await ref
        .watch(appSettingsRepositoryProvider)
        .readJson(settingsKey);
    final list = json?['pairs'];
    return {
      if (list is List)
        for (final p in list)
          if (p is String) p,
    };
  }

  Future<void> keepBoth(int a, int b) async {
    final next = {...state.value ?? await future, pairKey(a, b)};
    await ref.read(appSettingsRepositoryProvider).writeJson(settingsKey, {
      'pairs': next.toList()..sort(),
    });
    state = AsyncData(next);
  }

  static String pairKey(int a, int b) => a < b ? '$a-$b' : '$b-$a';
}

final keptBothProvider = AsyncNotifierProvider<KeptBothController, Set<String>>(
  KeptBothController.new,
);

/// Not yet sorted from where sorting starts (see [SortFrom]): spending
/// with no category and money in with no name,
/// newest first, leaving out what was skipped. Two rows on the same
/// account, day and amount with the same name are flagged as a likely
/// duplicate, unless the person kept both.
final unsortedItemsProvider = FutureProvider<List<UnsortedItem>>((ref) async {
  final from = await ref.watch(sortFromProvider.future);
  return [
    for (final i in await ref.watch(allUnsortedItemsProvider.future))
      if (from.asks(i.entry.date)) i,
  ];
});

/// Every row of Not yet sorted, before any start date (see
/// [unsortedItemsProvider]).
final allUnsortedItemsProvider = FutureProvider<List<UnsortedItem>>((
  ref,
) async {
  ref.watch(ledgerChangesProvider);
  final skipped = ref.watch(skippedKeysProvider);
  final kept = await ref.watch(keptBothProvider.future);
  final entries = await readLedgerHistory(
    ref,
    from: DateTime.utc(1970),
    to: DateTime.utc(3000),
  );
  final rows = <(LedgerEntry, UnsortedKind)>[];
  for (final e in entries) {
    if (skipped.contains(skippedTransactionKey(e.id))) continue;
    final role = roleOf(e);
    if (role == LedgerRole.awaitingPayee) {
      rows.add((e, UnsortedKind.noName));
    } else if (role == LedgerRole.spending && e.categoryId == null) {
      rows.add((e, UnsortedKind.noCategory));
    }
  }
  final twin = likelyDuplicates([for (final (e, _) in rows) e], kept);
  final byId = {for (final (e, _) in rows) e.id: e};
  String paidIn(LedgerEntry e) => e.originalCurrency ?? e.currency;
  return [
    for (final (e, kind) in rows)
      UnsortedItem(
        e,
        kind,
        duplicateOf: twin[e.id],
        duplicateByCard:
            twin[e.id] != null && paidIn(byId[twin[e.id]]!) != paidIn(e),
      ),
  ]..sort((a, b) => b.entry.occurredAt.compareTo(a.entry.occurredAt));
});

/// A card payment in another currency and its account's debit near it,
/// when no rate was kept for their day ([mayBeUnratedCardTwins]; L-9).
typedef UnratedCardPair = ({LedgerEntry card, LedgerEntry debit});

/// "Same payment?" for card payments with no rate (Phase 2, L-9): each
/// card payment left in another currency and the nearest debit on its
/// account that may be the same payment, from where sorting starts,
/// leaving out pairs the person kept as two. Read over every transaction,
/// sorted or not: the question is whether money left once or twice.
final unratedCardPairsProvider = FutureProvider<List<UnratedCardPair>>((
  ref,
) async {
  ref.watch(ledgerChangesProvider);
  final from = await ref.watch(sortFromProvider.future);
  final kept = await ref.watch(keptBothProvider.future);
  final accounts = await ref.watch(accountsRepositoryProvider).all();
  final entries = await readLedgerHistory(
    ref,
    from: DateTime.utc(1970),
    to: DateTime.utc(3000),
  );
  return [
    for (final p in unratedCardPairs(
      entries,
      accountCurrency: {for (final a in accounts) a.id: a.currency},
      answered: (a, b) => kept.contains(KeptBothController.pairKey(a, b)),
    ))
      if (from.asks(p.card.date)) p,
  ];
});

/// The rows of [rows] that look like one payment kept twice, each to the
/// other, leaving out pairs in [kept] ([KeptBothController.pairKey]): two
/// rows on the same account, day and amount, the same way, with the same
/// name; or a card payment in another currency and an account debit
/// close to it that were not merged, as their amounts only roughly agree
/// ([mayBeCardTwins], A12), when neither is already in a pair.
Map<int, int> likelyDuplicates(List<LedgerEntry> rows, Set<String> kept) {
  final seen = <String, int>{};
  final twin = <int, int>{};
  bool open(int a, int b) =>
      !twin.containsKey(a) &&
      !twin.containsKey(b) &&
      !kept.contains(KeptBothController.pairKey(a, b));
  for (final e in rows) {
    final key =
        '${e.accountId}|${e.date}|${e.amountMinor}|${e.direction}|'
        '${(e.counterpartyName ?? e.payeeName ?? '').toLowerCase()}';
    final other = seen[key];
    if (other != null &&
        !kept.contains(KeptBothController.pairKey(other, e.id))) {
      twin[e.id] = other;
      twin[other] = e.id;
    } else {
      seen[key] = e.id;
    }
  }
  for (final (i, a) in rows.indexed) {
    if (twin.containsKey(a.id)) continue;
    for (final b in rows.skip(i + 1)) {
      if (open(a.id, b.id) && mayBeCardTwins(a, b)) {
        twin[a.id] = b.id;
        twin[b.id] = a.id;
        break;
      }
    }
  }
  return twin;
}
