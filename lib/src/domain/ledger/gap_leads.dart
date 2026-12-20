import '../enums.dart';
import '../time/calendar.dart';
import 'balance_check.dart';
import 'balances.dart';
import 'fuliza_debt.dart';
import 'fuliza_terms.dart';
import 'ledger_entry.dart';

/// A message from the account's institution still waiting in Messages to
/// check, with what the reader makes of it.
class WaitingMessage {
  const WaitingMessage({
    required this.id,
    required this.receivedAt,
    this.amountMinor,
    this.direction,
  });

  /// The review item's id.
  final int id;
  final DateTime receivedAt;

  /// The reader's suggested amount and direction; null when it found none.
  final int? amountMinor;
  final TransactionDirection? direction;
}

/// One thing that may explain a [BalanceGap], with what one tap does.
sealed class GapLead {
  const GapLead();

  /// Whether it explains the whole gap on its own.
  bool get exact;
}

/// A waiting message whose suggested amount and direction are the gap's:
/// "Check this message".
class UnreadLead extends GapLead {
  const UnreadLead(this.message, {required this.exact});

  final WaitingMessage message;
  @override
  final bool exact;
}

/// A row on another account (or space) of exactly the gap: "Move it here".
class OtherAccountLead extends GapLead {
  const OtherAccountLead(this.entry, this.fix);

  final LedgerEntry entry;
  final MoveHere fix;
  @override
  bool get exact => true;
}

/// Money in on M-Pesa that M-Pesa may have kept [amountMinor] of to repay
/// Fuliza: "It went to Fuliza".
class FulizaLead extends GapLead {
  const FulizaLead(this.inflow, this.amountMinor);

  final LedgerEntry inflow;
  final int amountMinor;
  @override
  bool get exact => true;
}

/// The same payment twice: "Remove the copy" when that is safe.
class CopyLead extends GapLead {
  const CopyLead(this.hint);

  final GapHint hint;
  @override
  bool get exact => true;
}

/// The other side of a move between own accounts, on [entry]'s account
/// and of exactly the gap, with this side missing: "Went to your other
/// account". One tap adds this side and pairs the two.
class OwnMoveLead extends GapLead {
  const OwnMoveLead(this.entry);

  final LedgerEntry entry;
  @override
  bool get exact => true;
}

/// Money out of a round size with a Cash account to put it in: "Cash you
/// took out?". One tap adds it as a move into Cash, never as spending.
/// Only a guess from its size, so never [exact].
class CashLead extends GapLead {
  const CashLead(this.amountMinor, this.cashAccountId);

  final int amountMinor;
  final int cashAccountId;
  @override
  bool get exact => false;
}

/// A cash withdrawal's size: a whole multiple of 50 in the major unit, as
/// agents and ATMs pay out.
bool isCashSized(int minor) => minor > 0 && minor % 5000 == 0;

/// Everything behind one gap: what may explain it, best first, and what
/// happened on the account around it.
class GapPicture {
  const GapPicture({
    required this.leads,
    required this.around,
    required this.waiting,
    required this.fuliza,
  });

  /// Likely explanations, the likely missing one first.
  final List<GapLead> leads;

  /// The account's entries from the start of the earlier balance's day to
  /// the end of the later one's, oldest first.
  final List<LedgerEntry> around;

  /// Messages from the institution waiting to be checked over those days,
  /// oldest first.
  final List<WaitingMessage> waiting;

  /// Fuliza worked out from balances over those days.
  final List<FulizaAuto> fuliza;
}

/// Puts together what may explain [gap] on [account]: messages still
/// [waiting] (any from the institution), [all] entries on every account,
/// and the Fuliza worked out from M-Pesa's balances. [cashAccountId] is
/// the space's Cash account, for money out that may have been taken out
/// in cash.
///
/// Ranked: a waiting message of exactly the gap, a row of exactly the gap
/// on another account, the other side of an own move, Fuliza keeping part
/// of money in, a payment counted twice, then a cash withdrawal and
/// waiting messages of other amounts in the gap.
GapPicture gapPicture(
  AccountOpening account,
  BalanceGap gap,
  List<LedgerEntry> all, {
  List<WaitingMessage> waiting = const [],
  int? cashAccountId,
}) {
  final size = gap.gapMinor.abs();
  final out = gap.gapMinor < 0;
  final dayFrom = gap.from.date.startInstant;
  final dayTo = gap.to.date.addDays(1).startInstant;
  bool inDays(DateTime t) => !t.isBefore(dayFrom) && t.isBefore(dayTo);
  bool inGap(DateTime t) =>
      !t.isBefore(gap.from.occurredAt) && !t.isAfter(gap.to.occurredAt);

  final days = [
    for (final w in waiting)
      if (inDays(w.receivedAt)) w,
  ]..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
  final wanted = out
      ? TransactionDirection.outflow
      : TransactionDirection.inflow;
  final unread = [
    for (final w in days)
      if (w.direction == wanted && w.amountMinor != null)
        (
          w,
          (w.amountMinor! - size).abs() <=
              claimToleranceMinor(account.currency),
        ),
  ];

  final leads = <GapLead>[
    for (final (w, exact) in unread)
      if (exact && inGap(w.receivedAt)) UnreadLead(w, exact: true),
    for (final (w, exact) in unread)
      if (exact && !inGap(w.receivedAt)) UnreadLead(w, exact: true),
    for (final h in gap.hints)
      if (h.fix case final MoveHere fix) OtherAccountLead(h.entries.first, fix),
    for (final h in gap.hints)
      // Not one already waiting for a third account.
      if (h.cause == GapCause.unpairedTransfer &&
          h.entries.isNotEmpty &&
          (h.entries.first.transferAccountId ?? account.id) == account.id)
        OwnMoveLead(h.entries.first),
  ];

  final walk = account.canOweFuliza ? WalletWalk.of(account, all) : null;
  if (walk != null && out) {
    // Only Fuliza owed can be repaid: with nothing owed before the money
    // came in, the gap is a payment missing, not Fuliza.
    for (final e in gap.between) {
      if (e.isInflow &&
          !e.isCorrection &&
          e.kind != TransactionKind.fulizaDraw &&
          e.amountMinor >= size &&
          size <=
              walk.owedBefore(e) +
                  fulizaTerms.chargeAllowance(walk.owedBefore(e), 1)) {
        leads.add(FulizaLead(e, size));
        break;
      }
    }
  }
  for (final h in gap.hints) {
    if (h.cause == GapCause.countedTwice) leads.add(CopyLead(h));
  }
  if (out &&
      cashAccountId != null &&
      cashAccountId != account.id &&
      isCashSized(size)) {
    leads.add(CashLead(size, cashAccountId));
  }
  for (final (w, exact) in unread) {
    if (!exact && inGap(w.receivedAt)) leads.add(UnreadLead(w, exact: false));
  }

  final own = [
    for (final e in all)
      if (e.accountId == account.id &&
          e.currency == account.currency &&
          inDays(e.occurredAt))
        e,
  ]..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
  final auto = walk == null
      ? const <FulizaAuto>[]
      : [
          for (final a in walk.fuliza.auto)
            if (inDays(a.occurredAt)) a,
        ];
  return GapPicture(leads: leads, around: own, waiting: days, fuliza: auto);
}

/// Where money went on one account over a period, beyond what it was
/// spent on: what [whereItWent] adds up.
class MoneyLeaks {
  const MoneyLeaks({
    this.feesMinor = 0,
    this.fulizaMinor = 0,
    this.notExplainedMinor = 0,
  });

  /// Transaction costs and charges.
  final int feesMinor;

  /// Fuliza access fees and daily charges.
  final int fulizaMinor;

  /// Gaps between reported balances that nothing recorded explains.
  final int notExplainedMinor;

  bool get isEmpty =>
      feesMinor == 0 && fulizaMinor == 0 && notExplainedMinor == 0;
}

/// Fees, Fuliza charges and unexplained gaps on [account] whose time is in
/// [month], from [all] entries and the account's [check].
MoneyLeaks whereItWent(
  AccountOpening account,
  List<LedgerEntry> all,
  AccountCheck check, {
  required YearMonth month,
}) {
  final walk = WalletWalk.of(account, all);
  var fees = 0;
  var fuliza = 0;
  for (final e in walk.entries) {
    if (!month.contains(e.date)) continue;
    if (e.kind == TransactionKind.fulizaDraw) {
      fuliza += e.feeMinor;
    } else {
      fees += e.feeMinor;
      if (e.kind == TransactionKind.charge && e.isOutflow) {
        fees += e.amountMinor;
      }
    }
  }
  for (final a in walk.fuliza.auto) {
    if (a.kind == FulizaAutoKind.drawn && month.contains(a.entry.date)) {
      fuliza += a.feeMinor;
    }
  }
  fuliza += walk.fuliza.chargesIn(month);
  var gaps = 0;
  for (final g in check.gaps) {
    if (!g.claimed && month.contains(g.to.date)) gaps += g.gapMinor.abs();
  }
  return MoneyLeaks(
    feesMinor: fees,
    fulizaMinor: fuliza,
    notExplainedMinor: gaps,
  );
}
