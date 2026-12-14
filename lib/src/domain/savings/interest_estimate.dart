import '../money/amount_checks.dart';
import '../time/calendar.dart';

// Every figure here is an ESTIMATE shown to help plan. None of it is ever
// recognised as income: only interest that actually lands in an account
// counts (see `incomeOf` in ledger_role.dart). Audit N04.

/// Withholding tax rates on savings returns, in basis points. Statutory
/// figures: verify with KRA (kra.go.ke) or an accountant before relying on
/// them. Each is a named constant so nothing is hardcoded silently.
abstract final class SavingsWithholding {
  /// Interest paid to a Kenyan resident by a bank, a money market fund or
  /// on a fixed deposit: 15%, final tax (Income Tax Act, Third Schedule).
  /// Verify with KRA.
  static const residentInterest = 1500;

  /// Dividends and interest a SACCO pays its members: 5% (Income Tax Act,
  /// Third Schedule). Verify with KRA.
  static const saccoDividend = 500;

  /// Interest on infrastructure bonds the CBK lists as tax-exempt: 0%.
  /// Applies only to the specific bonds gazetted as exempt. Verify with
  /// KRA / CBK for each issue.
  static const exemptInfrastructureBond = 0;
}

/// Kenya's withholding tax on interest for a resident, in basis points
/// (15%): taken before the interest lands, so the net is what arrives.
/// See [SavingsWithholding] for other products.
const withholdingBasisPoints = SavingsWithholding.residentInterest;

/// Days in the year for daily accrual (actual/365, as Kenyan banks and
/// money market funds quote).
const daysInYear = 365;

/// [amountMinor] times [basisPoints] over [divisor] basis-point units,
/// rounded half up to the minor unit. Every estimate rounds this one way.
int _share(int amountMinor, int basisPoints, int divisor) =>
    (amountMinor * basisPoints + divisor ~/ 2) ~/ divisor;

/// The withholding tax on [interestMinor] at [basisPoints] (15% unless
/// another product's rate is given).
int withholdingOn(
  int interestMinor, {
  int basisPoints = withholdingBasisPoints,
}) => _share(interestMinor, basisPoints, 10000);

/// About a month's interest at a yearly rate of [basisPoints] on
/// [balanceMinor]: before tax, the tax, and what lands. An estimate only;
/// the interest that actually lands is what counts as income.
///
/// The default is simple interest for a twelfth of a year. Money market
/// funds accrue daily and compound; [MonthlyEstimate.compoundedDaily]
/// models that.
class MonthlyEstimate {
  factory MonthlyEstimate({
    required int balanceMinor,
    required int basisPoints,
    int withholdingBasisPoints = withholdingBasisPoints,
  }) {
    final gross = balanceMinor <= 0
        ? 0
        : _share(balanceMinor, basisPoints, 10000 * 12);
    return MonthlyEstimate._(
      gross,
      withholdingOn(gross, basisPoints: withholdingBasisPoints),
    );
  }

  /// Interest accrued daily over [days] at a yearly rate of [basisPoints]
  /// (actual/365), each day's interest rounded half up to the minor unit
  /// and added to the balance, as a money market fund credits it. All
  /// integer arithmetic.
  factory MonthlyEstimate.compoundedDaily({
    required int balanceMinor,
    required int basisPoints,
    int days = 30,
    int withholdingBasisPoints = withholdingBasisPoints,
  }) {
    var balance = balanceMinor;
    if (balance > 0) {
      for (var i = 0; i < days; i++) {
        balance += _share(balance, basisPoints, 10000 * daysInYear);
      }
    }
    final gross = balanceMinor <= 0 ? 0 : balance - balanceMinor;
    return MonthlyEstimate._(
      gross,
      withholdingOn(gross, basisPoints: withholdingBasisPoints),
    );
  }

  const MonthlyEstimate._(this.grossMinor, this.taxMinor);

  final int grossMinor;
  final int taxMinor;
  int get netMinor => grossMinor - taxMinor;
}

/// How a fixed deposit's interest is counted.
enum DayCount {
  /// Whole months, each a twelfth of a year (the app's figure so far).
  monthsOver12,

  /// The actual days from start to maturity over 365, as most Kenyan
  /// banks compute it. Verify with the bank's own terms.
  actual365,
}

/// A fixed deposit's terms and what it pays: simple interest at a fixed
/// yearly rate for whole months.
class FixedDepositTerms {
  FixedDepositTerms({
    required int amountMinor,
    required int basisPoints,
    required this.start,
    required int termMonths,
    this.paidMonthly = false,
    this.dayCount = DayCount.monthsOver12,
    this.withholdingBasisPoints = SavingsWithholding.residentInterest,
  }) : amountMinor = notNegative(amountMinor, 'amountMinor'),
       basisPoints = notNegative(basisPoints, 'basisPoints'),
       termMonths = positive(termMonths, 'termMonths');

  final int amountMinor;
  final int basisPoints;
  final CalendarDate start;
  final int termMonths;

  /// Interest paid out each month rather than at maturity.
  final bool paidMonthly;

  final DayCount dayCount;
  final int withholdingBasisPoints;

  /// The day it matures: [termMonths] after [start], on the same day of
  /// the month, or the month's last day when it is shorter.
  CalendarDate get maturity {
    final month = start.yearMonth.addMonths(termMonths);
    final day = start.day > month.dayCount ? month.dayCount : start.day;
    return CalendarDate(month.year, month.month, day);
  }

  /// The days from [start] to [maturity].
  int get termDays => start.daysUntil(maturity);

  /// Interest over the whole term, before tax.
  int get interestMinor => switch (dayCount) {
    DayCount.monthsOver12 => _share(
      amountMinor,
      basisPoints * termMonths,
      10000 * 12,
    ),
    DayCount.actual365 => _share(
      amountMinor,
      basisPoints * termDays,
      10000 * daysInYear,
    ),
  };

  /// Interest each month, before tax, when it is paid monthly.
  int get monthlyInterestMinor => _share(amountMinor, basisPoints, 10000 * 12);

  int get taxMinor =>
      withholdingOn(interestMinor, basisPoints: withholdingBasisPoints);

  /// What comes back at maturity: the amount and the interest after tax,
  /// or only the amount when the interest was paid out each month.
  int get backAtMaturityMinor =>
      paidMonthly ? amountMinor : amountMinor + interestMinor - taxMinor;
}
