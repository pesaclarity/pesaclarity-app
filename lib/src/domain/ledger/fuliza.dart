import '../enums.dart';
import '../time/calendar.dart';
import 'fuliza_debt.dart';
import 'fuliza_terms.dart';
import 'ledger_entry.dart';

/// Fuliza draws, repayments and Fuliza's charges, as the journal posts
/// them.
///
/// Every charge and every repayment comes from walking each M-Pesa wallet
/// ([fulizaWalks]), the same walk the journal posts from (audit D3, D6):
/// a draw message's access fee, daily charges a verified price list lets
/// M-Pesa's figures show (on the days they accrued), and what came off
/// Fuliza owed, whether a repayment message says so or only the wallet's
/// balances show it. Nothing here works charges out by its own rule, so
/// Debts, Insights and Your year show what the journal charges. What a
/// repayment paid beyond the draws and the charges the evidence shows is
/// unexplained, never a fee (audit D1, D2, D7).
class FulizaLedger {
  FulizaLedger._(
    this._principalByRepaymentId,
    this._chargedWith,
    this._daily,
    this.outstandingMinor,
  );

  /// Works through [entries], which should hold every entry of the M-Pesa
  /// wallets (their balances show what M-Pesa repaid with no message).
  ///
  /// [repaid] is what each entry repaid of Fuliza, by entry id, when the
  /// journal's postings are at hand: given, those are the repayments, and
  /// a repayment message it leaves out repaid nothing (its money in did).
  /// Without it, the wallets' walks say the same. [rules] are Fuliza's
  /// price lists ([fulizaRules] when not given), as the journal reads them.
  factory FulizaLedger.of(
    Iterable<LedgerEntry> entries, {
    Map<int, int>? repaid,
    FulizaRules? rules,
  }) {
    final all = entries.toList();
    final chargedWith = <int, (CalendarDate, int)>{};
    final dailyOn = <int, int>{};
    final daily = <FulizaDailyCharge>[];
    final walked = <int, int>{};
    for (final walk in fulizaWalks(all, rules: rules)) {
      final debt = walk.fuliza;
      var owedBefore = 0;
      for (final e in walk.entries) {
        var accrued = 0;
        for (final c in debt.dailyOn(e.id)) {
          accrued += c.amountMinor;
          daily.add(c);
        }
        if (accrued != 0) dailyOn[e.id] = accrued;
        final own = debt.chargesOn(e.id) - accrued;
        if (own != 0) chargedWith[e.id] = (e.date, own);
        final owedAfter = walk.owedAfter(e);
        final paid = owedBefore - owedAfter + accrued;
        if (paid > 0) walked[e.id] = paid;
        owedBefore = owedAfter;
      }
    }
    final paidBy = repaid ?? walked;

    final fuliza =
        all
            .where(
              (e) =>
                  e.kind == TransactionKind.fulizaDraw ||
                  e.kind == TransactionKind.fulizaRepayment ||
                  paidBy.containsKey(e.id),
            )
            .toList()
          ..sort(compareFulizaEntries);

    // What was drawn comes off first, then the charges owed with it.
    final principals = <int, int>{};
    var outstanding = 0;
    var charges = 0;
    for (final entry in fuliza) {
      charges += (chargedWith[entry.id]?.$2 ?? 0) + (dailyOn[entry.id] ?? 0);
      if (entry.kind == TransactionKind.fulizaDraw) {
        outstanding += entry.amountMinor;
        continue;
      }
      var left = paidBy[entry.id] ?? 0;
      final principal = left < outstanding ? left : outstanding;
      outstanding -= principal;
      left -= principal;
      charges -= left < charges ? left : charges;
      principals[entry.id] = principal;
    }
    daily.sort((a, b) => a.date.compareTo(b.date));
    return FulizaLedger._(
      principals,
      chargedWith,
      List.unmodifiable(daily),
      outstanding + charges,
    );
  }

  final Map<int, int> _principalByRepaymentId;
  final Map<int, (CalendarDate, int)> _chargedWith;
  final List<FulizaDailyCharge> _daily;

  /// Draws and the charges owed with them not yet repaid at the end of the
  /// entries.
  final int outstandingMinor;

  /// The Fuliza charges posted with [entry] itself, on its day: a booked
  /// draw's access fee. Daily charges post on their own days
  /// ([dailyCharges]).
  int chargesWith(LedgerEntry entry) => _chargedWith[entry.id]?.$2 ?? 0;

  /// The Fuliza charges posted with [entry] beyond the cost its own
  /// message printed (counted as its fee): zero for a draw, whose printed
  /// access fee is that charge.
  int feeOf(LedgerEntry entry) =>
      entry.kind == TransactionKind.fulizaDraw ? 0 : chargesWith(entry);

  /// Daily charges, each on the day it accrued, oldest first.
  List<FulizaDailyCharge> get dailyCharges => _daily;

  /// Daily charges on days from [from] up to, not including, [to] (by the
  /// start of their day, as the journal dates them).
  int dailyChargesIn(DateTime from, DateTime to) => _daily
      .where((c) {
        final at = c.date.startInstant;
        return !at.isBefore(from) && at.isBefore(to);
      })
      .fold(0, (sum, c) => sum + c.amountMinor);

  /// Every Fuliza charge on days in [month]: those posted with entries and
  /// daily charges.
  int chargesInMonth(YearMonth month) {
    var sum = 0;
    for (final (date, minor) in _chargedWith.values) {
      if (month.contains(date)) sum += minor;
    }
    for (final c in _daily) {
      if (month.contains(c.date)) sum += c.amountMinor;
    }
    return sum;
  }

  /// What a repayment paid off the amounts drawn, leaving out the charges;
  /// the whole amount, less [feeOf], for anything else.
  int principalOf(LedgerEntry entry) =>
      _principalByRepaymentId[entry.id] ?? entry.amountMinor - feeOf(entry);

  /// What [entry] paid off the amounts drawn when it is not a Fuliza
  /// message: M-Pesa keeping its money for Fuliza; zero otherwise.
  int repaidFrom(LedgerEntry entry) =>
      entry.kind == TransactionKind.fulizaRepayment
      ? 0
      : _principalByRepaymentId[entry.id] ?? 0;

  /// Draws and repayments whose Nairobi date falls in [month], with every
  /// Fuliza charge on its days ([chargesInMonth]).
  FulizaMonth month(Iterable<LedgerEntry> entries, YearMonth month) {
    var draws = 0;
    var drawCount = 0;
    var repayments = 0;
    for (final entry in entries) {
      if (!month.contains(entry.date)) continue;
      if (entry.kind == TransactionKind.fulizaDraw) {
        draws += entry.amountMinor;
        drawCount++;
      } else if (entry.kind == TransactionKind.fulizaRepayment) {
        repayments += entry.amountMinor;
      }
    }
    return FulizaMonth(
      month: month,
      drawsMinor: draws,
      drawCount: drawCount,
      repaymentsMinor: repayments,
      feesMinor: chargesInMonth(month),
    );
  }
}

/// One month of Fuliza use.
class FulizaMonth {
  const FulizaMonth({
    required this.month,
    required this.drawsMinor,
    required this.drawCount,
    required this.repaymentsMinor,
    required this.feesMinor,
  });

  final YearMonth month;
  final int drawsMinor;
  final int drawCount;
  final int repaymentsMinor;
  final int feesMinor;
}

/// Oldest first; at the same instant draws come before repayments, then by id.
int compareFulizaEntries(LedgerEntry a, LedgerEntry b) {
  final byTime = a.occurredAt.compareTo(b.occurredAt);
  if (byTime != 0) return byTime;
  final byKind = (a.kind == TransactionKind.fulizaDraw ? 0 : 1).compareTo(
    b.kind == TransactionKind.fulizaDraw ? 0 : 1,
  );
  if (byKind != 0) return byKind;
  return a.id.compareTo(b.id);
}
