import '../time/calendar.dart';
import 'interest_estimate.dart';

/// What a savings account earns, as the person set it: a money market
/// fund's current yield, or a fixed deposit's rate and term. Rates only
/// drive estimates; the interest that lands is what counts as income.
class AccountRate {
  const AccountRate({
    required this.basisPoints,
    required this.setAt,
    this.start,
    this.termMonths,
    this.paidMonthly = false,
  });

  /// Yearly rate in basis points (1,050 = 10.5%), before tax.
  final int basisPoints;

  /// When the rate was last set.
  final DateTime setAt;

  /// A fixed deposit's start; null for a variable yield.
  final CalendarDate? start;
  final int? termMonths;
  final bool paidMonthly;

  /// A fixed deposit's terms on [amountMinor]; null for a variable yield.
  FixedDepositTerms? termsOn(int amountMinor) {
    final start = this.start;
    final months = termMonths;
    if (start == null || months == null || months <= 0) return null;
    return FixedDepositTerms(
      amountMinor: amountMinor,
      basisPoints: basisPoints,
      start: start,
      termMonths: months,
      paidMonthly: paidMonthly,
    );
  }
}
