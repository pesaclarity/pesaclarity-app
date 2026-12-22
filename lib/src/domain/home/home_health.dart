import '../ledger/balance_check.dart';
import '../ledger/balances.dart';
import '../review/review_item_info.dart';

/// How much a balance difference matters, for Financial health. Nothing
/// here interrupts Home: only an issue the person reports does (owner
/// decision 6, revised). The rule is documented in
/// docs/audit/experience/10-significance-and-reported-issues.md.
enum GapSignificance {
  /// Within one unit of the currency: rounding in fees and charges.
  rounding,

  /// A record proves the reason (the same receipt or message twice, a
  /// Fuliza message, a move naming this account, rounding), so the fix is
  /// named. A reason that only fits the amount does not count (B10).
  explained,

  /// Unexplained but small, for its currency and for the money around it.
  minor,

  /// Unexplained and large: shown first and marked in Financial health.
  significant,
}

/// Below this many whole units a gap is never significant on its own.
const significanceFloorUnits = 100;

/// From this many whole units a gap is always significant.
const significanceCeilingUnits = 1000;

/// Between the floor and the ceiling, a gap is significant when it is at
/// least this share (per cent) of the money it sits in: the reported
/// balance or the flow between the two checkpoints, whichever is larger.
const significanceSharePercent = 5;

/// How much [gap] on an account in [currency] matters. Uses the currency's
/// minor-unit precision, the absolute size, its share of the balance and
/// flow around it, and the hints the balance check found.
GapSignificance significanceOf(BalanceGap gap, String currency) {
  final unit = claimToleranceMinor(currency);
  final size = gap.gapMinor.abs();
  if (size <= unit) return GapSignificance.rounding;
  // Only a hint a record proves explains a gap; one that only fits the
  // amount is a candidate, and the gap is weighed by its size (B10).
  if (gap.hints.any((h) => h.proven)) return GapSignificance.explained;
  if (size >= significanceCeilingUnits * unit) {
    return GapSignificance.significant;
  }
  if (size < significanceFloorUnits * unit) return GapSignificance.minor;
  var flow = 0;
  for (final e in gap.between) {
    flow += e.amountMinor.abs();
  }
  final reference = gap.reportedMinor.abs() > flow
      ? gap.reportedMinor.abs()
      : flow;
  return size * 100 >= significanceSharePercent * reference
      ? GapSignificance.significant
      : GapSignificance.minor;
}

final _confirmed = RegExp(r'\bconfirmed\b', caseSensitive: false);
final _balance = RegExp('balance', caseSensitive: false);

/// Whether [item] is an M-Pesa transaction message the app recognised but
/// could not read, such as a confirmation whose balance it could not take
/// out. Financial health lists it apart from other messages to check.
bool isUnreadMpesaTransaction(ReviewItemInfo item) {
  final body = item.body;
  if (item.institutionId != 'mpesa' ||
      body == null ||
      item.resolvedAt != null) {
    return false;
  }
  return _confirmed.hasMatch(body) && _balance.hasMatch(body);
}
