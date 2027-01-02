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
/// repayment paid beyond the draws, the charges the evidence shows and
/// what was owed from before the records is unexplained, never a fee
/// (audit D1, D2, D7).
class FulizaLedger {
  FulizaLedger._(
    this._principalByRepaymentId,
    this._splits,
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
    final beforeOn = <int, int>{};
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
        final before = debt.beforeRecordsOn(e.id);
        if (before != 0) beforeOn[e.id] = before;
        final owedAfter = walk.owedAfter(e);
        // Debt from before the records that [e] shows and pays at once is
        // in neither figure, and is repaid all the same.
        final paid = owedBefore + before - owedAfter + accrued;
        if (paid > 0) walked[e.id] = paid;
        owedBefore = owedAfter;
      }
    }
    // The journal posts what was owed from before the records against
    // Opening balances, not Fuliza owed, so it is added back here: it was
    // repaid, never spending, a cost or income (HX-63).
    final paidBy = repaid == null
        ? walked
        : {
            ...repaid,
            for (final MapEntry(key: id, value: minor) in beforeOn.entries)
              if (walked.containsKey(id)) id: (repaid[id] ?? 0) + minor,
          };

    final fuliza =
        all
            .where(
              (e) =>
                  e.kind == TransactionKind.fulizaDraw ||
                  e.kind == TransactionKind.fulizaRepayment ||
                  paidBy.containsKey(e.id) ||
                  beforeOn.containsKey(e.id),
            )
            .toList()
          ..sort(compareFulizaEntries);

    // What was drawn comes off first, oldest draw first, then the access
    // fees and the daily charges owed with it, then what was owed from
    // before the records (owner decision D-23). That last is never split
    // into what was drawn and what was charged: nothing shows which.
    final principals = <int, int>{};
    final splits = <int, FulizaRepaymentSplit>{};
    final open = <(LedgerEntry, int)>[];
    var fees = 0;
    var charges = 0;
    var before = 0;
    int take(int left, int owed) => left < owed ? left : owed;
    for (final entry in fuliza) {
      fees += chargedWith[entry.id]?.$2 ?? 0;
      charges += dailyOn[entry.id] ?? 0;
      before += beforeOn[entry.id] ?? 0;
      if (entry.kind == TransactionKind.fulizaDraw) {
        open.add((entry, entry.amountMinor));
        continue;
      }
      final paid = paidBy[entry.id] ?? 0;
      var left = paid;
      final draws = <(LedgerEntry, int)>[];
      while (left > 0 && open.isNotEmpty) {
        final (draw, owed) = open.first;
        final part = take(left, owed);
        draws.add((draw, part));
        left -= part;
        if (part == owed) {
          open.removeAt(0);
        } else {
          open[0] = (draw, owed - part);
        }
      }
      final feesPaid = take(left, fees);
      fees -= feesPaid;
      left -= feesPaid;
      final chargesPaid = take(left, charges);
      charges -= chargesPaid;
      left -= chargesPaid;
      final beforePaid = take(left, before);
      before -= beforePaid;
      left -= beforePaid;
      final drawn = draws.fold(0, (sum, d) => sum + d.$2);
      principals[entry.id] = drawn + beforePaid;
      if (paid > 0) {
        splits[entry.id] = FulizaRepaymentSplit(
          draws: List.unmodifiable(draws),
          accessFeesMinor: feesPaid,
          dailyChargesMinor: chargesPaid,
          beforeRecordsMinor: beforePaid,
          unexplainedMinor: left,
        );
      }
    }
    daily.sort((a, b) => a.date.compareTo(b.date));
    return FulizaLedger._(
      principals,
      splits,
      chargedWith,
      List.unmodifiable(daily),
      open.fold(0, (sum, d) => sum + d.$2) + fees + charges + before,
    );
  }

  final Map<int, int> _principalByRepaymentId;
  final Map<int, FulizaRepaymentSplit> _splits;

  /// What repayment [entry] paid, by what the records show it paid off
  /// (owner decision D-23); null when it repaid nothing of Fuliza.
  FulizaRepaymentSplit? splitOf(LedgerEntry entry) => _splits[entry.id];
  final Map<int, (CalendarDate, int)> _chargedWith;
  final List<FulizaDailyCharge> _daily;

  /// Draws, the charges owed with them and what was owed from before the
  /// records, not yet repaid at the end of the entries.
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

  /// What a repayment paid off the amounts drawn and off what was owed from
  /// before the records, leaving out the charges the records show (counted
  /// as costs when charged); the whole amount, less [feeOf], for anything
  /// else.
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

/// What one Fuliza repayment paid off, by what the records show (owner
/// decision D-23): the draws, oldest first, then their access fees, the
/// daily charges, what was owed from before the records, and any rest no
/// record explains. The parts add up to what it repaid.
class FulizaRepaymentSplit {
  const FulizaRepaymentSplit({
    required this.draws,
    required this.accessFeesMinor,
    required this.dailyChargesMinor,
    required this.beforeRecordsMinor,
    required this.unexplainedMinor,
  });

  /// Each draw it paid off, with how much of it.
  final List<(LedgerEntry, int)> draws;
  final int accessFeesMinor;
  final int dailyChargesMinor;

  /// Owed before the first Fuliza message on record; never split into
  /// drawn and charged.
  final int beforeRecordsMinor;
  final int unexplainedMinor;

  int get drawsMinor => draws.fold(0, (sum, d) => sum + d.$2);

  int get totalMinor =>
      drawsMinor +
      accessFeesMinor +
      dailyChargesMinor +
      beforeRecordsMinor +
      unexplainedMinor;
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
