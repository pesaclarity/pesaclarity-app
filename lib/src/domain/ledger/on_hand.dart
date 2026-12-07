import '../books/journal_balances.dart';
import '../enums.dart';
import '../time/calendar.dart';
import 'balances.dart';
import 'ledger_entry.dart';

/// Account kinds whose balance can be unknown: a bank or other account
/// whose messages carry no balance. M-Pesa's messages print its balance,
/// cash starts from what the person counts.
const _mayBeUnknown = {AccountType.bank, AccountType.other};

/// Whether nothing anchors [account]'s balance: it opened at zero, no
/// message printed a balance and the person set none. What its entries add
/// up to from zero is no balance at all (a bank whose spending was read
/// but whose deposits were not reads far below zero), so On hand cannot be
/// known while it counts.
///
/// Once the opening's source is kept (`AccountOpening.openingKnown`, the
/// bank balances work), that replaces the zero-opening test here.
bool balanceUnanchored(AccountOpening account, Iterable<LedgerEntry> all) =>
    _mayBeUnknown.contains(account.type) &&
    account.openingBalanceMinor == 0 &&
    !all.any(
      (e) =>
          e.accountId == account.id &&
          e.currency == account.currency &&
          e.balanceAfterMinor != null,
    );

/// Day-to-day money at the start of a day: each day-to-day account's real
/// worth (Fuliza owed taken off), less the rainy day fund and what is set
/// aside for goals. Savings accounts (SACCO, money market) are not counted.
class OnHand {
  const OnHand({
    required this.byAccount,
    required this.rainyDayMinor,
    required this.fulizaOwedMinor,
    this.goalsWantedMinor = 0,
    this.unknownAccountIds = const {},
  });

  /// What day-to-day [accounts] held at the start of [today], from the
  /// journal's [balances]. A balance set by hand today (in [entries])
  /// counts from the start of the day, so Home follows the figure the
  /// person just typed. [goalsKeptMinor] is what the goals kept aside
  /// hold (see `GoalsAside`).
  factory OnHand.at(
    Iterable<AccountOpening> accounts,
    Iterable<LedgerEntry> entries, {
    required JournalBalances balances,
    required CalendarDate today,
    required int rainyDayMinor,
    int goalsKeptMinor = 0,
  }) {
    final list = entries.toList();
    final start = today.startInstant;
    final byAccount = <int, int>{};
    var owed = 0;
    final unknown = <int>{};
    for (final account in accounts) {
      if (account.isSavings) continue;
      if (balanceUnanchored(account, list)) {
        unknown.add(account.id);
        continue;
      }
      final setToday = list
          .where(
            (e) =>
                e.accountId == account.id &&
                e.currency == account.currency &&
                e.isCorrection &&
                e.date == today,
          )
          .fold(0, (sum, e) => sum + e.signedMinor);
      byAccount[account.id] = balances.heldAt(account, at: start) + setToday;
      owed += balances.fulizaOwedAt(account, at: today.addDays(1).startInstant);
    }
    return OnHand(
      byAccount: byAccount,
      rainyDayMinor: rainyDayMinor,
      fulizaOwedMinor: owed,
      goalsWantedMinor: goalsKeptMinor,
      unknownAccountIds: unknown,
    );
  }

  /// Day-to-day accounts whose balance nobody knows (see
  /// [balanceUnanchored]); left out of [byAccount].
  final Set<int> unknownAccountIds;

  /// Whether every day-to-day account's balance is known. Without that,
  /// [totalMinor] is only part of the money and safe to spend is unknown.
  bool get known => unknownAccountIds.isEmpty;

  /// Each day-to-day account's worth, by account id.
  final Map<int, int> byAccount;

  /// Money in the rainy day fund: still in the accounts, not for spending.
  final int rainyDayMinor;

  /// Fuliza owed now, already taken off its account in [byAccount].
  final int fulizaOwedMinor;

  /// What the goals kept aside hold while nothing has dipped into them.
  final int goalsWantedMinor;

  int get accountsMinor => byAccount.values.fold(0, (sum, v) => sum + v);

  /// The accounts less the rainy day fund, before goals are set aside.
  int get beforeGoalsMinor => accountsMinor - rainyDayMinor;

  /// What is set aside for goals: all they hold, or, once spending has
  /// gone past the free money, as much as is left. Never below zero.
  int get goalsAsideMinor {
    final before = beforeGoalsMinor;
    if (before <= 0 || goalsWantedMinor <= 0) return 0;
    return before < goalsWantedMinor ? before : goalsWantedMinor;
  }

  /// How much spending has dipped into the goals kept aside.
  int get goalsDippedMinor => goalsWantedMinor - goalsAsideMinor;

  /// On hand: the accounts less the rainy day fund and what is set aside
  /// for goals. Zero, not below, when spending has only dipped into the
  /// goals; below zero when Fuliza or an overdraft is more than the money.
  int get totalMinor => beforeGoalsMinor - goalsAsideMinor;
}
