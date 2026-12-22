import '../enums.dart';
import '../time/calendar.dart';
import 'fuliza_terms.dart';
import 'ledger_entry.dart';

/// Fuliza draws, repayments and the fees hidden in the repayments.
///
/// Fuliza fees are repayments minus what was drawn, access fees included:
/// the access fee a draw's message names is its own fee, counted on the
/// draw, so it is owed with the draw. Each repayment first clears what is
/// still outstanding and only the excess (daily charges) is a fee, dated on
/// the repayment. Over a full draw-and-repay cycle the fees
/// equal repayments minus draws, and a draw on the 30th repaid on the 2nd
/// never shows a negative fee in either month.
///
/// Only evidence makes a fee, by the same rule as the journal
/// ([FulizaTerms.repaymentCharges]): a repayment before any Fuliza was
/// seen repaid debt from before the records, one added by hand is never a
/// fee, and the excess is daily charges only when the repayment's message
/// says what is left, up to what the terms allow. The rest of an excess is
/// unexplained, not a fee (audit D1, D7).
class FulizaLedger {
  FulizaLedger._(
    this._feeByRepaymentId,
    this._principalByRepaymentId,
    this.outstandingMinor,
  );

  /// Works through [entries] in time order. Entries other than Fuliza draws
  /// and repayments are ignored.
  ///
  /// [repaid] is what each entry repaid of Fuliza, by entry id, when that
  /// is known better than the messages say: the journal's postings, or
  /// M-Pesa keeping incoming money with no repayment message ([FulizaAuto]).
  /// Given, those are the repayments, and a repayment message it leaves out
  /// repaid nothing (its money in did).
  factory FulizaLedger.of(
    Iterable<LedgerEntry> entries, {
    Map<int, int>? repaid,
  }) {
    final fuliza =
        entries
            .where(
              (e) =>
                  e.kind == TransactionKind.fulizaDraw ||
                  e.kind == TransactionKind.fulizaRepayment ||
                  (repaid?.containsKey(e.id) ?? false),
            )
            .toList()
          ..sort(compareFulizaEntries);

    final fees = <int, int>{};
    final principals = <int, int>{};
    var outstanding = 0;
    var accessFees = 0;
    var seen = false;
    // The day the debt was last known exactly, and the day it started.
    CalendarDate? known;
    CalendarDate? since;
    for (final entry in fuliza) {
      if (entry.kind == TransactionKind.fulizaDraw) {
        if (outstanding + accessFees == 0) since = entry.date;
        outstanding += entry.amountMinor;
        // The access fee is owed with the draw and counted as a fee on it
        // (its transaction cost), so paying it back is no second fee.
        accessFees += entry.feeMinor;
        if (entry.owedAfterMinor != null) known = entry.date;
        seen = true;
      } else {
        final owed = outstanding + accessFees;
        var left = repaid == null ? entry.amountMinor : repaid[entry.id] ?? 0;
        final principal = left < outstanding ? left : outstanding;
        outstanding -= principal;
        left -= principal;
        final access = left < accessFees ? left : accessFees;
        accessFees -= access;
        left -= access;
        principals[entry.id] = principal;
        final from = known ?? since;
        fees[entry.id] = fulizaTerms.repaymentCharges(
          excessMinor: left,
          owedMinor: owed,
          days: from?.daysUntil(entry.date),
          seen: seen,
          stated: entry.owedAfterMinor != null,
          manual: entry.source == TransactionSource.manual,
        );
        seen = true;
        if (entry.owedAfterMinor != null || outstanding + accessFees == 0) {
          known = entry.date;
          if (outstanding + accessFees == 0) since = null;
        }
      }
    }
    return FulizaLedger._(fees, principals, outstanding + accessFees);
  }

  final Map<int, int> _feeByRepaymentId;
  final Map<int, int> _principalByRepaymentId;

  /// Draws and their access fees not yet repaid at the end of the entries.
  final int outstandingMinor;

  /// The fee share of a repayment; zero for anything else.
  int feeOf(LedgerEntry entry) => _feeByRepaymentId[entry.id] ?? 0;

  /// What a repayment paid off the amounts drawn, leaving out the access
  /// fees (counted on their draws) and any further fee ([feeOf]); the
  /// whole amount for anything else.
  int principalOf(LedgerEntry entry) =>
      _principalByRepaymentId[entry.id] ?? entry.amountMinor - feeOf(entry);

  /// What [entry] paid off the amounts drawn when it is not a Fuliza
  /// message: M-Pesa keeping its money for Fuliza (see [FulizaLedger.of]'s
  /// `repaid`); zero otherwise.
  int repaidFrom(LedgerEntry entry) =>
      entry.kind == TransactionKind.fulizaRepayment
      ? 0
      : _principalByRepaymentId[entry.id] ?? 0;

  /// Draws, repayments and fees whose Nairobi date falls in [month].
  FulizaMonth month(Iterable<LedgerEntry> entries, YearMonth month) {
    var draws = 0;
    var drawCount = 0;
    var repayments = 0;
    var fees = 0;
    for (final entry in entries) {
      if (!month.contains(entry.date)) continue;
      if (entry.kind == TransactionKind.fulizaDraw) {
        draws += entry.amountMinor;
        drawCount++;
        fees += entry.feeMinor;
      } else if (entry.kind == TransactionKind.fulizaRepayment) {
        repayments += entry.amountMinor;
        fees += feeOf(entry);
      }
    }
    return FulizaMonth(
      month: month,
      drawsMinor: draws,
      drawCount: drawCount,
      repaymentsMinor: repayments,
      feesMinor: fees,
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
