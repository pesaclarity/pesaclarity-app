import '../../core/money/exchange_rates.dart';
import '../../core/money/money.dart';
import '../books/journal_balances.dart';
import '../time/calendar.dart';
import 'balances.dart';
import 'bank_balances.dart';
import 'ledger_entry.dart';

/// A part of On hand that could not be read (Phase 1, SB-11). With one,
/// On hand is not known: no total is shown, and Safe to spend waits.
enum OnHandGap {
  /// Which M-Pesa lines are left out of On hand.
  untrackedLines,

  /// What the accounts hold for another space.
  otherSpacesMoney,
}

/// A day-to-day account left out of On hand because its currency has no
/// rate for the day (see [OnHand.leftOutAccountIds]), with what the
/// screens need to name it and ask for the rate.
class LeftOutAccount {
  const LeftOutAccount({
    required this.id,
    required this.name,
    required this.currency,
  });

  final int id;
  final String name;
  final String currency;

  @override
  bool operator ==(Object other) =>
      other is LeftOutAccount &&
      other.id == id &&
      other.name == name &&
      other.currency == currency;

  @override
  int get hashCode => Object.hash(id, name, currency);
}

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
    this.leftOutAccountIds = const {},
    this.notOwnMinor = 0,
    this.uncountedCashAccountIds = const {},
    this.notRead = const {},
  });

  /// What day-to-day [accounts] held at the start of [today], from the
  /// journal's [balances]. A balance set by hand today (in [entries])
  /// counts from the start of the day, so Home follows the figure the
  /// person just typed. A bank nothing anchors yet ([isUnanchored]) is
  /// left out: what its entries add up to from zero is no balance. Money
  /// waiting for a bank's message is on its way, not available, so it is
  /// left out here, as from the Balances total (C4, I9).
  /// [goalsKeptMinor] is what the goals kept aside hold (see `GoalsAside`).
  ///
  /// Every figure is in [currency] (the base currency without it): an
  /// account in another currency counts at the [converter]'s rate for the
  /// day, and with no rate it is left out ([leftOutAccountIds]), never
  /// added as if its units were the base's (E3). [notOwnMinor] is what
  /// the accounts hold for another space: in them, but not the person's
  /// to spend ([spendableMinor]).
  factory OnHand.at(
    Iterable<AccountOpening> accounts,
    Iterable<LedgerEntry> entries, {
    required JournalBalances balances,
    required CalendarDate today,
    required int rainyDayMinor,
    int goalsKeptMinor = 0,
    String? currency,
    CurrencyConverter? converter,
    int notOwnMinor = 0,
    Set<OnHandGap> notRead = const {},
  }) {
    final base = currency ?? BaseCurrency.code;
    final list = entries.toList();
    final start = today.startInstant;
    final byAccount = <int, int>{};
    var owed = 0;
    final unknown = <int>{};
    final leftOut = <int>{};
    final uncounted = <int>{};
    // [minor] of [from] in [base] on [today]; null with no rate.
    int? inBase(int minor, String from) => from == base
        ? minor
        : converter?.convertTo(minor, from, base, start)?.minor;
    for (final account in accounts) {
      if (account.isSavings) continue;
      if (inBase(0, account.currency) == null) {
        leftOut.add(account.id);
        continue;
      }
      if (isUnanchored(account, list)) {
        unknown.add(account.id);
        continue;
      }
      if (isUncountedCash(account, list)) uncounted.add(account.id);
      final setToday = list
          .where(
            (e) =>
                e.accountId == account.id &&
                e.currency == account.currency &&
                e.isCorrection &&
                e.date == today,
          )
          .fold(0, (sum, e) => sum + e.signedMinor);
      // Money on its way to a bank is the person's (net worth counts it in
      // transit) but not spendable until the bank shows it (C4).
      // Fuliza owed always comes off, whether or not its rows are shown:
      // Track Fuliza only hides them (owner's decision D-3, 26 Dec 2026).
      byAccount[account.id] = inBase(
        balances.worthAt(account, at: start) + setToday,
        account.currency,
      )!;
      owed += inBase(
        balances.fulizaOwedCountedAt(
          account,
          at: today.addDays(1).startInstant,
        ),
        account.currency,
      )!;
    }
    return OnHand(
      byAccount: byAccount,
      rainyDayMinor: rainyDayMinor,
      fulizaOwedMinor: owed,
      goalsWantedMinor: goalsKeptMinor,
      unknownAccountIds: unknown,
      leftOutAccountIds: leftOut,
      notOwnMinor: notOwnMinor,
      uncountedCashAccountIds: uncounted,
      notRead: notRead,
    );
  }

  /// Day-to-day accounts in a currency with no rate for the day: left out
  /// of [byAccount], and of every total.
  final Set<int> leftOutAccountIds;

  /// What the accounts hold for another space (decision 0027).
  final int notOwnMinor;

  /// What Safe to spend and Until next money start from: On hand less
  /// what the accounts hold for another space, and less cash in hand
  /// nobody has counted ([uncountedCashMinor]). One figure for both (E13).
  int get spendableMinor => totalMinor - notOwnMinor - uncountedCashMinor;

  /// Cash in hand accounts nobody has counted (see [isUncountedCash]): in
  /// [byAccount], shown as unverified, but left out of what Safe to spend
  /// shares until counted (owner's decision D-2, audit SB-5).
  final Set<int> uncountedCashAccountIds;

  /// What those accounts read as holding, when more than nothing.
  int get uncountedCashMinor => uncountedCashAccountIds.fold(0, (sum, id) {
    final held = byAccount[id] ?? 0;
    return held > 0 ? sum + held : sum;
  });

  /// Day-to-day accounts whose balance nobody knows (see
  /// [isUnanchored]); left out of [byAccount].
  final Set<int> unknownAccountIds;

  /// Parts of On hand that could not be read ([OnHandGap]).
  final Set<OnHandGap> notRead;

  /// Whether every day-to-day account's balance is known, and every part
  /// of On hand was read. Without that, [totalMinor] is only part of the
  /// money and safe to spend is unknown: never a part shown as the whole.
  ///
  /// Known is not complete: an account with no rate for the day is left
  /// out ([leftOutAccountIds]) while On hand stays known ([partial]).
  bool get known => unknownAccountIds.isEmpty && notRead.isEmpty;

  /// Whether On hand is known but leaves out accounts with no exchange
  /// rate: its figure is shown, always with what it leaves out, and Safe
  /// to spend is withheld until they have a rate or are left out on
  /// purpose (D-30). Never a part shown as the whole.
  bool get partial => known && leftOutAccountIds.isNotEmpty;

  /// Whether [totalMinor] is all the day-to-day money: known, and nothing
  /// left out for want of a rate. Only then do Safe to spend and Until
  /// next money work out a figure from it.
  bool get complete => known && leftOutAccountIds.isEmpty;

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
