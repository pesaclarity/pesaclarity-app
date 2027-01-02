import '../enums.dart';
import '../time/calendar.dart';
import 'balances.dart';
import 'bank_balances.dart';
import 'ledger_entry.dart';
import 'message_identity.dart' show printsCode;

/// Why two reported balances might not add up.
enum GapCause {
  /// The same payment is in twice: from a message and a statement, or two
  /// messages.
  countedTwice,

  /// A payment of exactly the gap is recorded under another account.
  wrongAccount,

  /// A payment recorded the wrong way round would make up the gap.
  wrongDirection,

  /// One side of a move between the person's own accounts is missing here.
  unpairedTransfer,

  /// A Fuliza draw or its fee explains the gap.
  fuliza,

  /// Not explained by any message the app read: a message it could not
  /// read, one that never arrived, or a payment not recorded. The app does
  /// not assume which.
  missed,

  /// The balance was read or typed while checking a message and does not
  /// follow from the one before, so it is left out.
  doubtfulBalance,

  /// Small differences, each within rounding, that add up to more than
  /// rounding in one month (B3).
  rounding,
}

/// What one tap can safely do about a gap.
sealed class GapFix {
  const GapFix();
}

/// Removes [entryId], a clear duplicate copy of [keptId].
class RemoveCopy extends GapFix {
  const RemoveCopy(this.entryId, this.keptId);

  final int entryId;
  final int keptId;
}

/// Moves [entryId] onto the account with the gap.
class MoveHere extends GapFix {
  const MoveHere(this.entryId, this.toAccountId);

  final int entryId;
  final int toAccountId;
}

/// One likely reason for a gap, with the entries behind it. A hint is a
/// candidate: arithmetic alone (an amount that happens to fit) never
/// proves it (audit B10). It is [proven] only when a record says so.
class GapHint {
  const GapHint(
    this.cause, {
    this.entries = const [],
    this.fix,
    this.proven = false,
  });

  final GapCause cause;

  /// Whether a record proves the reason, beyond the amount fitting: the
  /// same receipt code or message twice, a Fuliza message printing the
  /// amount, a move that names this account, or rounding (B3).
  final bool proven;

  /// The entries the reason is about; empty for [GapCause.missed].
  final List<LedgerEntry> entries;

  /// The safe one-tap fix, or null when only a correction will do.
  final GapFix? fix;
}

/// A balance kept from a balance enquiry on [accountId] (S6, L-4): what
/// the institution said the balance was [at], with no transaction.
typedef BalanceEnquiry = ({
  int observationId,
  int accountId,
  DateTime at,
  int balanceMinor,
});

/// Two checkpoints on one account whose entries do not add up.
class BalanceGap {
  const BalanceGap({
    required this.accountId,
    required this.from,
    required this.to,
    required this.expectedMinor,
    required this.reportedMinor,
    required this.between,
    required this.hints,
    this.claimed = false,
  });

  final int accountId;

  /// Whether [to] holds a claimed balance (read or typed while checking a
  /// message), which balances leave out, rather than a reported one.
  final bool claimed;

  /// The earlier checkpoint and the later one that does not follow from it.
  final LedgerEntry from;
  final LedgerEntry to;

  /// What the later checkpoint should have said, from the earlier one and
  /// the entries in between.
  final int expectedMinor;
  final int reportedMinor;

  /// The entries after [from] up to and including [to].
  final List<LedgerEntry> between;

  /// Likely reasons, most likely first. Never empty: the last resort is
  /// [GapCause.missed].
  final List<GapHint> hints;

  /// What the account has that the entries do not explain: positive when it
  /// holds more than the entries say.
  int get gapMinor => reportedMinor - expectedMinor;
}

/// Where an account's balance stands against its own messages.
enum BalanceStatus {
  /// Every recent pair of reported balances adds up.
  matches,

  /// The latest reported balance does not follow from the one before.
  off,

  /// Cash: nothing reports it, so it is counted now and then.
  countAgain,

  /// No message has reported a balance yet.
  notReported,
}

/// One account's balance check.
class AccountCheck {
  const AccountCheck({
    required this.account,
    required this.status,
    required this.gaps,
    this.lastReported,
    this.lastCounted,
    this.sinceLastCheckpoint = const [],
    this._latestOff,
  });

  /// Whether the latest reported balance itself is off, when [status] is
  /// widened by a caller (Balances marks any recent gap as off).
  final bool? _latestOff;

  final AccountOpening account;
  final BalanceStatus status;

  /// Every gap found, oldest first.
  final List<BalanceGap> gaps;

  /// The newest entry whose message reported a balance.
  final LedgerEntry? lastReported;

  /// When the person last set the balance by hand, or opened the account.
  final DateTime? lastCounted;

  /// The newest gap, which sets the badge.
  BalanceGap? get latestGap => gaps.isEmpty ? null : gaps.last;

  /// Whether any gap was ever found, current or earlier. For the balance
  /// check and the books; Home warns on [currentGap] only.
  bool get needsALook => gaps.isNotEmpty;

  /// Entries after [lastReported], which the shown balance adds to it.
  final List<LedgerEntry> sinceLastCheckpoint;

  /// The gap that ends at the latest reported balance, so today's balance
  /// does not follow from the one before; null when it does.
  BalanceGap? get currentGap =>
      (_latestOff ?? status == BalanceStatus.off) ? latestGap : null;

  /// Gaps before the latest reported balance. They do not affect today's
  /// balance, which the later message sets.
  List<BalanceGap> get earlierGaps {
    final current = currentGap;
    return [
      for (final g in gaps)
        if (!identical(g, current)) g,
    ];
  }
}

/// Walks [account]'s checkpoints in [entries] and finds where two reported
/// balances do not add up, with likely reasons. [entries] may hold every
/// account's: entries on other accounts are looked at for payments that
/// may belong here.
///
/// A gap that ends at a correction is the person's own figure, so it never
/// counts as a gap, except on a bank whose messages carry no balance
/// ([reportsNoBalance]): there the balances the person set are the only
/// checkpoints, so a later one that does not follow from the one before,
/// less its own correction, is a gap like any other. Once a bank has such
/// a balance it matches or not as an account with messages does.
///
/// A difference of at most one unit is rounding and matches. Those small
/// differences are added up per account and calendar month: once they come
/// to more than one unit, they are a [GapCause.rounding] gap (B3), as the
/// books keep every one of them in Not yet sorted.
///
/// [enquiries] are balances the person kept from balance enquiries (S6,
/// L-4, D-19): each is checked against what the entries say at its time,
/// once the account has a starting figure, and one that does not follow
/// is a gap closing on it. They move no figure and start nothing.
AccountCheck checkAccount(
  AccountOpening account,
  Iterable<LedgerEntry> entries, {
  Iterable<BalanceEnquiry> enquiries = const [],
}) {
  final all = entries.toList();
  final walk = WalletWalk.of(account, all);
  final own = walk.entries;
  final tolerance = claimToleranceMinor(account.currency);
  final setOnly = reportsNoBalance(account, own);
  LedgerEntry? lastSet;

  final gaps = <BalanceGap>[];
  LedgerEntry? previous;
  LedgerEntry? lastReported;
  DateTime? lastCounted = account.openingDate;
  var running = account.openingBalanceMinor;
  // Rounding differences let through this month, and where they started.
  var drift = 0;
  LedgerEntry? driftFrom;
  int? driftMonth;

  List<LedgerEntry> since(LedgerEntry? from, LedgerEntry to) => [
    for (final x in own)
      if (from == null || _chronological(x, from) > 0)
        if (_chronological(x, to) <= 0) x,
  ];

  final waiting = [
    for (final q in enquiries)
      if (q.accountId == account.id) q,
  ]..sort((a, b) => a.at.compareTo(b.at));
  var nextEnquiry = 0;
  // Checks the kept enquiries before [until] (all, when null) against
  // what the entries say then.
  void checkEnquiries([DateTime? until]) {
    while (nextEnquiry < waiting.length &&
        (until == null || waiting[nextEnquiry].at.isBefore(until))) {
      final q = waiting[nextEnquiry++];
      if (previous == null && !account.openingFixed) continue;
      if ((q.balanceMinor - running).abs() <= tolerance) continue;
      final to = LedgerEntry(
        id: enquiryEntryId(q.observationId),
        accountId: account.id,
        occurredAt: q.at,
        amountMinor: 0,
        direction: TransactionDirection.inflow,
        kind: TransactionKind.bank,
        currency: account.currency,
        source: TransactionSource.manual,
        claimedBalanceMinor: q.balanceMinor,
      );
      final between = [
        for (final x in since(previous, to))
          if (!x.occurredAt.isAfter(q.at)) x,
      ];
      final from = previous ?? (between.isEmpty ? to : between.first);
      gaps.add(
        BalanceGap(
          accountId: account.id,
          from: from,
          to: to,
          expectedMinor: running,
          reportedMinor: q.balanceMinor,
          between: between,
          claimed: true,
          hints: _hints(
            account,
            walk,
            between,
            all,
            from,
            to,
            q.balanceMinor - running,
          ),
        ),
      );
    }
  }

  for (final e in own) {
    checkEnquiries(e.occurredAt);
    if (e.isCorrection && e.balanceAfterMinor != null) {
      lastCounted = e.occurredAt;
    }
    running += walk.change(e) + walk.fundedBy(e);
    // A repayment message read before the money it came from shows the
    // balance after both; the walk leaves it out.
    final trusted = e.balanceAfterMinor != null && walk.isCheckpoint(e);
    final claimed = e.claimedBalanceMinor;
    if (!trusted && (claimed == null || e.balanceAfterMinor != null)) {
      continue;
    }
    if (!e.isCorrection) lastReported = e;

    if (trusted) {
      final reported = checkpointWallet(account, e);
      final bySet = setOnly && e.isCorrection;
      if (bySet) lastSet = e;
      // What the entries say, without the person's own correction when it
      // is a bank's only kind of checkpoint.
      final expected = bySet ? running - walk.change(e) : running;
      // The first reported balance starts the account, unless the person
      // or the bank gave its opening: then it is checked against that
      // (B2). A correction is the person's own figure.
      // A gap of at most one unit is rounding in fees and charges.
      final checked =
          (previous != null || (account.openingFixed && !e.isCorrection)) &&
          (!e.isCorrection || bySet);
      final day = CalendarDate.local(e.occurredAt);
      final month = day.year * 12 + day.month;
      if (month != driftMonth || (e.isCorrection && !bySet)) {
        drift = 0;
        driftFrom = null;
        driftMonth = month;
      }
      final off = (reported - expected).abs() > tolerance;
      if (checked && off && !confirmedByCorrection(e, own, account)) {
        final between = since(previous, e);
        // Checked against the opening, it runs from the first entry.
        final from = previous ?? between.first;
        gaps.add(
          BalanceGap(
            accountId: account.id,
            from: from,
            to: e,
            expectedMinor: expected,
            reportedMinor: reported,
            between: between,
            hints: _hints(
              account,
              walk,
              between,
              all,
              from,
              e,
              reported - expected,
            ),
          ),
        );
      } else if (checked && !off && reported != expected) {
        driftFrom ??= previous;
        drift += reported - expected;
        if (drift.abs() > tolerance) {
          final between = since(driftFrom, e);
          gaps.add(
            BalanceGap(
              accountId: account.id,
              from: driftFrom ?? between.first,
              to: e,
              expectedMinor: reported - drift,
              reportedMinor: reported,
              between: between,
              hints: const [GapHint(GapCause.rounding, proven: true)],
            ),
          );
          drift = 0;
          driftFrom = null;
        }
      }
      previous = e;
      running = reported;
    } else if ((claimed! - running).abs() > tolerance) {
      // A balance read or typed while checking a message that does not
      // follow: left out of balances, and named here.
      gaps.add(
        BalanceGap(
          accountId: account.id,
          from: previous ?? e,
          to: e,
          expectedMinor: running,
          reportedMinor: claimed,
          between: since(previous, e),
          claimed: true,
          hints: [
            GapHint(GapCause.doubtfulBalance, entries: [e]),
          ],
        ),
      );
    } else {
      previous = e;
      running = claimed;
    }
  }

  checkEnquiries();

  final last = lastReported ?? lastSet;
  final status = account.type == AccountType.cash && last == null
      ? BalanceStatus.countAgain
      : last == null
      ? BalanceStatus.notReported
      : gaps.isNotEmpty && _chronological(gaps.last.to, last) >= 0
      ? BalanceStatus.off
      : BalanceStatus.matches;
  return AccountCheck(
    account: account,
    status: status,
    gaps: gaps,
    lastReported: last,
    lastCounted: lastCounted,
    sinceLastCheckpoint: last == null
        ? const []
        : [
            for (final x in own)
              if (_chronological(x, last) > 0) x,
          ],
  );
}

/// Likely reasons for a [gap] between [from] and [to], most likely first.
List<GapHint> _hints(
  AccountOpening account,
  WalletWalk walk,
  List<LedgerEntry> between,
  List<LedgerEntry> all,
  LedgerEntry from,
  LedgerEntry to,
  int gap,
) {
  final hints = <GapHint>[];

  // Counted twice: removing one copy closes the gap.
  for (var i = 0; i < between.length; i++) {
    for (var j = i + 1; j < between.length; j++) {
      final a = between[i];
      final b = between[j];
      if (a.direction != b.direction ||
          a.amountMinor != b.amountMinor ||
          a.date != b.date ||
          a.isCorrection ||
          b.isCorrection) {
        continue;
      }
      final copy = _copyOf(a, b);
      if (walk.change(copy) != -gap) continue;
      final kept = identical(copy, a) ? b : a;
      final sameMessage =
          a.source == TransactionSource.sms &&
          b.source == TransactionSource.sms &&
          a.occurredAt == b.occurredAt &&
          a.kind == b.kind;
      final sameCode =
          printsCode(a.receiptNo) &&
          a.receiptNo!.trim().toUpperCase() ==
              b.receiptNo?.trim().toUpperCase();
      final proven = sameCode || sameMessage;
      hints.add(
        GapHint(
          GapCause.countedTwice,
          entries: [kept, copy],
          // One tap removes a row only when a record proves it a copy: a
          // matching amount and day is not enough (B10).
          fix: proven && copy.balanceAfterMinor == null
              ? RemoveCopy(copy.id, kept.id)
              : null,
          proven: proven,
        ),
      );
    }
  }

  // Recorded under another account: moving it here closes the gap.
  for (final e in all) {
    if (e.accountId == account.id ||
        e.currency != account.currency ||
        e.transferPairId != null ||
        e.isCorrection ||
        e.balanceAfterMinor != null ||
        e.occurredAt.isBefore(from.occurredAt) ||
        e.occurredAt.isAfter(to.occurredAt)) {
      continue;
    }
    if (e.signedMinor - e.feeMinor == gap) {
      hints.add(
        GapHint(
          GapCause.wrongAccount,
          entries: [e],
          fix: MoveHere(e.id, account.id),
        ),
      );
    }
  }

  // The wrong way round: flipping it would move the balance twice its size.
  for (final e in between) {
    if (e.isCorrection || identical(e, to)) continue;
    if (-2 * e.signedMinor == gap) {
      hints.add(GapHint(GapCause.wrongDirection, entries: [e]));
    }
  }

  // The other side of a move between own accounts, missing here.
  const slack = Duration(minutes: 30);
  for (final e in all) {
    if (e.accountId == account.id ||
        e.transferPairId != null ||
        e.currency != account.currency ||
        e.isCorrection ||
        e.occurredAt.isBefore(from.occurredAt.subtract(slack)) ||
        e.occurredAt.isAfter(to.occurredAt.add(slack))) {
      continue;
    }
    final transferish =
        e.transferAccountId == account.id ||
        e.categoryType == CategoryType.transfer ||
        e.kind == TransactionKind.bank;
    if (transferish && -e.signedMinor == gap) {
      hints.add(
        GapHint(
          GapCause.unpairedTransfer,
          entries: [e],
          proven: e.transferAccountId == account.id,
        ),
      );
    }
  }

  // Fuliza.
  for (final e in between) {
    if (e.kind != TransactionKind.fulizaDraw &&
        e.kind != TransactionKind.fulizaRepayment) {
      continue;
    }
    final size = gap.abs();
    if (size == e.amountMinor ||
        size == e.feeMinor ||
        size == e.amountMinor + e.feeMinor) {
      // The Fuliza message prints the amount and fee: a record.
      hints.add(GapHint(GapCause.fuliza, entries: [e], proven: true));
    }
  }

  if (hints.isEmpty) hints.add(const GapHint(GapCause.missed));
  return hints;
}

/// Of two copies of one payment, the one to remove: a statement line or a
/// hand-typed one before a message, one without a reported balance before
/// one with, else the newer.
LedgerEntry _copyOf(LedgerEntry a, LedgerEntry b) {
  int rank(LedgerEntry e) =>
      (e.balanceAfterMinor != null ? 4 : 0) +
      (e.source == TransactionSource.sms ? 2 : 0);
  final byRank = rank(a).compareTo(rank(b));
  if (byRank != 0) return byRank < 0 ? a : b;
  return a.id > b.id ? a : b;
}

int _chronological(LedgerEntry a, LedgerEntry b) {
  final byTime = a.occurredAt.compareTo(b.occurredAt);
  return byTime != 0 ? byTime : a.order.compareTo(b.order);
}
