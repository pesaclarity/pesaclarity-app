import '../time/calendar.dart';

/// Kenya's withholding tax on interest, in basis points (15%): taken
/// before the interest lands, so the net is what arrives.
const withholdingBasisPoints = 1500;

/// [amountMinor] times [basisPoints] over [divisor] basis-point units,
/// rounded half up to the minor unit.
int _share(int amountMinor, int basisPoints, int divisor) =>
    (amountMinor * basisPoints + divisor ~/ 2) ~/ divisor;

/// The withholding tax on [interestMinor].
int withholdingOn(int interestMinor) =>
    _share(interestMinor, withholdingBasisPoints, 10000);

/// About a month's interest at a yearly rate of [basisPoints] on
/// [balanceMinor]: before tax, the tax, and what lands. An estimate only;
/// the interest that actually lands is what counts as income.
class MonthlyEstimate {
  factory MonthlyEstimate({
    required int balanceMinor,
    required int basisPoints,
  }) {
    final gross = balanceMinor <= 0
        ? 0
        : _share(balanceMinor, basisPoints, 10000 * 12);
    return MonthlyEstimate._(gross, withholdingOn(gross));
  }

  const MonthlyEstimate._(this.grossMinor, this.taxMinor);

  final int grossMinor;
  final int taxMinor;
  int get netMinor => grossMinor - taxMinor;
}

/// A fixed deposit's terms and what it pays: simple interest at a fixed
/// yearly rate for whole months.
class FixedDepositTerms {
  const FixedDepositTerms({
    required this.amountMinor,
    required this.basisPoints,
    required this.start,
    required this.termMonths,
    this.paidMonthly = false,
  }) : assert(termMonths > 0, 'a term is at least a month');

  final int amountMinor;
  final int basisPoints;
  final CalendarDate start;
  final int termMonths;

  /// Interest paid out each month rather than at maturity.
  final bool paidMonthly;

  /// The day it matures: [termMonths] after [start], on the same day of
  /// the month, or the month's last day when it is shorter.
  CalendarDate get maturity {
    final month = start.yearMonth.addMonths(termMonths);
    final day = start.day > month.dayCount ? month.dayCount : start.day;
    return CalendarDate(month.year, month.month, day);
  }

  /// Interest over the whole term, before tax.
  int get interestMinor =>
      _share(amountMinor, basisPoints * termMonths, 10000 * 12);

  /// Interest each month, before tax, when it is paid monthly.
  int get monthlyInterestMinor => _share(amountMinor, basisPoints, 10000 * 12);

  int get taxMinor => withholdingOn(interestMinor);

  /// What comes back at maturity: the amount and the interest after tax,
  /// or only the amount when the interest was paid out each month.
  int get backAtMaturityMinor =>
      paidMonthly ? amountMinor : amountMinor + interestMinor - taxMinor;
}
