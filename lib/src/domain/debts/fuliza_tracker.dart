import '../enums.dart';
import '../ledger/fuliza.dart';
import '../ledger/fuliza_debt.dart';
import '../ledger/fuliza_terms.dart';
import '../ledger/ledger_entry.dart';
import '../time/calendar.dart';

/// One month of Fuliza use, with the days spent overdrawn.
class FulizaTrackerMonth {
  const FulizaTrackerMonth({
    required this.usage,
    required this.daysOverdrawn,
    required this.isClimbing,
  });

  /// Draws, repayments and Fuliza's charges, from [FulizaLedger].
  final FulizaMonth usage;

  /// Nairobi days on which some Fuliza was owed, even for an hour.
  final int daysOverdrawn;

  /// Used more than the month before: more days overdrawn and more drawn.
  /// The cue for a gentle nudge.
  final bool isClimbing;

  YearMonth get month => usage.month;
}

/// Fuliza draws, fees and days overdrawn per month, from the ledger.
///
/// What is owed, and so the days overdrawn, comes from walking each M-Pesa
/// wallet ([WalletWalk]): M-Pesa repays Fuliza from money coming in, often
/// with no repayment message, and only the wallet's balances show it
/// (audit D5). Draws and repayments per month come from Fuliza's own
/// messages; its charges from the same walks, as the journal posts them
/// ([FulizaLedger], audit D6).
class FulizaTracker {
  FulizaTracker._(
    this._entries,
    this._ledger,
    this._overdrawnDays,
    this.outstandingMinor,
  );

  /// Reads the M-Pesa wallets in [entries] that show any Fuliza draw or
  /// repayment, each as if it opened with nothing just before its first
  /// entry. Fuliza still owed after the last entry counts as owed up to
  /// [asOf] (the last Fuliza entry's day when not given).
  ///
  /// [rules] are Fuliza's price lists ([fulizaRules] when not given), as
  /// the journal reads them.
  factory FulizaTracker.of(
    Iterable<LedgerEntry> entries, {
    CalendarDate? asOf,
    FulizaRules? rules,
  }) {
    final all = entries.toList();
    final fuliza = all.where(_isFuliza).toList()..sort(compareFulizaEntries);

    final days = <CalendarDate>{};
    var outstanding = 0;
    for (final walk in fulizaWalks(all, rules: rules)) {
      CalendarDate? owedSince;
      for (final e in walk.entries) {
        final owed = walk.owedAfter(e);
        if (owed > 0) {
          owedSince ??= e.date;
        } else if (owedSince != null) {
          _addDays(days, owedSince, e.date);
          owedSince = null;
        }
      }
      if (owedSince != null) {
        final end = asOf ?? fuliza.last.date;
        _addDays(days, owedSince, end.isBefore(owedSince) ? owedSince : end);
      }
      outstanding += walk.fuliza.owedMinor;
    }

    return FulizaTracker._(
      fuliza,
      FulizaLedger.of(all, rules: rules),
      days,
      outstanding,
    );
  }

  final List<LedgerEntry> _entries;
  final FulizaLedger _ledger;
  final Set<CalendarDate> _overdrawnDays;

  /// Fuliza still owed after the entries, as the wallets show it.
  final int outstandingMinor;

  int daysOverdrawnIn(YearMonth month) =>
      _overdrawnDays.where(month.contains).length;

  FulizaTrackerMonth month(YearMonth month) {
    final usage = _ledger.month(_entries, month);
    final days = daysOverdrawnIn(month);
    final previous = _ledger.month(_entries, month.previous);
    return FulizaTrackerMonth(
      usage: usage,
      daysOverdrawn: days,
      isClimbing:
          days > daysOverdrawnIn(month.previous) &&
          usage.drawsMinor > previous.drawsMinor,
    );
  }

  /// Every month from [from] to [to], inclusive, oldest first.
  List<FulizaTrackerMonth> months(YearMonth from, YearMonth to) => [
    for (var m = from; m.compareTo(to) <= 0; m = m.next) month(m),
  ];
}

bool _isFuliza(LedgerEntry e) =>
    e.kind == TransactionKind.fulizaDraw ||
    e.kind == TransactionKind.fulizaRepayment;

void _addDays(Set<CalendarDate> days, CalendarDate from, CalendarDate to) {
  for (var d = from; !d.isAfter(to); d = d.addDays(1)) {
    days.add(d);
  }
}
