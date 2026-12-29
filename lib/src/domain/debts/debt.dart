import '../../core/money/money.dart';
import '../enums.dart';
import '../money/amount_checks.dart';
import '../payees/payee_identifier.dart';
import '../time/calendar.dart';
import 'next_due.dart';

/// Basis points in a whole, times twelve months: the divisor that turns an
/// annual rate in basis points into one month's interest.
const _monthlyRateDivisor = 10000 * 12;

/// One debt as the payoff rules see it: what is owed now, in integer minor
/// units, with its rate and the payment the lender or family expects.
class Debt {
  Debt({
    required this.id,
    required this.lender,
    required this.type,
    required int balanceMinor,
    String? currency,
    int annualRateBasisPoints = 0,
    int minimumPaymentMinor = 0,
    bool? isFormal,
    this.instalments = const [],
    this.payeeId,
    this.accountId,
    this.identifiers = const [],
    this.nextDue,
    this.lastPayment,
    this.lastPaymentRef,
    this.payments = const [],
    this.interestMethod = InterestMethod.reducing,
    this.borrowedMinor,
    int overpaidMinor = 0,
    this.recordsBalanceMinor,
    this.unexplainedMinor = 0,
    this.gapItemId,
    this.gapDisputed = false,
  }) : currency = currency ?? BaseCurrency.code,
       overpaidMinor = notNegative(overpaidMinor, 'overpaidMinor'),
       isFormal = isFormal ?? type != DebtType.family,
       balanceMinor = notNegative(balanceMinor, 'balanceMinor'),
       annualRateBasisPoints = notNegative(
         annualRateBasisPoints,
         'annualRateBasisPoints',
       ),
       minimumPaymentMinor = notNegative(
         minimumPaymentMinor,
         'minimumPaymentMinor',
       );

  final int id;

  /// What was repaid beyond what was owed (D10): [balanceMinor] stays at
  /// zero and this says by how much the lender was overpaid.
  final int overpaidMinor;

  /// What the person's own records add up to: the debt's sub-ledger in
  /// the journal (D2, doc 20 §5), signed (below zero: overpaid). Null
  /// where the debt has none (Fuliza, a supplier, a Business). Where the
  /// lender stated a balance, [balanceMinor] is the lender's figure (owner
  /// decision, 24 Dec 2026) and this may differ from it until the person
  /// answers the gap ([gapItemId]).
  final int? recordsBalanceMinor;

  /// What the lender's latest stated balance shows beyond the person's
  /// records that nobody has answered yet, signed (above zero: the lender
  /// says more is owed): the sum of the debt's open reconciliation items.
  final int unexplainedMinor;

  /// The open reconciliation item for the lender's latest stated balance,
  /// when one is waiting for the person's answer ("Repaid outside
  /// messages?").
  final int? gapItemId;

  /// Whether the person said No to the latest gap: the lender's figure
  /// still shows, with what their records add up to beside it.
  final bool gapDisputed;
  final String lender;
  final DebtType type;

  /// What is owed now.
  final int balanceMinor;
  final String currency;

  /// Annual interest rate in basis points (1,250 = 12.5%).
  final int annualRateBasisPoints;

  /// The monthly payment the lender expects. For a family loan with
  /// [instalments], the instalments are used instead.
  final int minimumPaymentMinor;

  /// Agreed instalments still to pay on a family or friend loan, oldest
  /// first. Empty for formal debts and for family loans with no plan.
  final List<DebtInstalment> instalments;

  /// The payee repayments go to, for spotting repayments in the ledger.
  final int? payeeId;

  /// The account a Fuliza or overdraft debt is owed on: what is owed is
  /// that account's, counted once through it (Phase 1, NW-2, NW-3).
  final int? accountId;

  /// Raw identifiers repayments go to, such as the lender's paybill.
  final List<PayeeIdentifier> identifiers;

  /// When the next instalment is due, from the lender's messages or typed
  /// by the person. Null when not known.
  final NextDue? nextDue;

  /// The latest repayment, linked from a message or recorded by hand.
  final DebtPayment? lastPayment;

  /// How the rate is charged.
  final InterestMethod interestMethod;

  /// What was first owed when the debt was added; null when not known.
  /// Read as the amount first borrowed for a flat rate.
  final int? borrowedMinor;

  /// Where [lastPayment] is kept and its interest part; null with it.
  final RepaymentRef? lastPaymentRef;

  /// Every repayment, linked from a message or recorded by hand, newest
  /// first; [lastPayment] is the first.
  final List<DebtPayment> payments;

  /// False for family and friend loans. Defaults from [type].
  final bool isFormal;

  /// Family and friend loans never get interest maths, whatever rate is set.
  bool get chargesInterest => isFormal && annualRateBasisPoints > 0;

  /// One month's interest on [balance], rounded half up to the minor unit.
  int monthlyInterestOn(int balance) {
    if (!chargesInterest || balance <= 0) return 0;
    return (balance * annualRateBasisPoints + _monthlyRateDivisor ~/ 2) ~/
        _monthlyRateDivisor;
  }

  /// One month's interest while [balance] is still owed, as the rate is
  /// charged: on [balance] for a reducing balance; for a flat rate, on
  /// [interestBase] (the amount first borrowed) every month until the
  /// debt is cleared, however much has been repaid. Nothing once cleared.
  int monthlyInterestCharged(int balance) {
    if (balance <= 0) return 0;
    return monthlyInterestOn(
      interestMethod == InterestMethod.flat ? interestBase : balance,
    );
  }

  /// A guess at the interest in one month's payment, to fill in for the
  /// person to check against the statement: a month's interest on what is
  /// owed now for a reducing balance, or on [interestBase] for a flat
  /// rate, to the whole unit, as statements print it. Only ever a
  /// suggestion; what the person enters is kept.
  int suggestedMonthlyInterest() =>
      (monthlyInterestOn(interestBase) + 50) ~/ 100 * 100;

  /// What the rate is charged on: what is owed now for a reducing balance;
  /// for a flat rate, the amount first borrowed. The app keeps what was
  /// owed when the debt was added ([borrowedMinor]), which is the amount
  /// borrowed for a loan added when it was taken; without it, what is
  /// owed now.
  int get interestBase => interestMethod == InterestMethod.flat
      ? borrowedMinor ?? balanceMinor
      : balanceMinor;

  /// What is due in [month] before any extra.
  ///
  /// With [instalments], the instalments due in [month]; when
  /// [includeOverdue] is set, also those due earlier, so a missed instalment
  /// is caught up. Otherwise [minimumPaymentMinor]. Not capped at the balance.
  int scheduledPaymentMinor(YearMonth month, {bool includeOverdue = false}) {
    if (instalments.isEmpty) return minimumPaymentMinor;
    var due = 0;
    for (final instalment in instalments) {
      final dueMonth = instalment.dueDate.yearMonth;
      if (dueMonth == month || (includeOverdue && dueMonth < month)) {
        due += instalment.amountMinor;
      }
    }
    return due;
  }

  Debt withBalance(int balanceMinor) => Debt(
    id: id,
    lender: lender,
    type: type,
    balanceMinor: balanceMinor,
    currency: currency,
    annualRateBasisPoints: annualRateBasisPoints,
    minimumPaymentMinor: minimumPaymentMinor,
    isFormal: isFormal,
    instalments: instalments,
    payeeId: payeeId,
    identifiers: identifiers,
    nextDue: nextDue,
    lastPayment: lastPayment,
    lastPaymentRef: lastPaymentRef,
    payments: payments,
    interestMethod: interestMethod,
    borrowedMinor: borrowedMinor,
  );

  @override
  String toString() => 'Debt($id, ${type.name} $lender $balanceMinor)';
}

/// One agreed instalment on a family or friend loan.
class DebtInstalment {
  DebtInstalment({required this.dueDate, required int amountMinor})
    : amountMinor = positive(amountMinor, 'amountMinor');

  final CalendarDate dueDate;
  final int amountMinor;

  @override
  bool operator ==(Object other) =>
      other is DebtInstalment &&
      other.dueDate == dueDate &&
      other.amountMinor == amountMinor;

  @override
  int get hashCode => Object.hash(dueDate, amountMinor);

  @override
  String toString() => 'DebtInstalment($dueDate, $amountMinor)';
}

extension on YearMonth {
  bool operator <(YearMonth other) => compareTo(other) < 0;
}

/// What the person types about a debt on its sheet.
class DebtDetails {
  const DebtDetails({
    required this.lender,
    required this.type,
    required this.annualRateBasisPoints,
    required this.minimumPaymentMinor,
    required this.isFormal,
    this.interestMethod = InterestMethod.reducing,
  });

  final String lender;
  final DebtType type;

  /// Null for no interest.
  final int? annualRateBasisPoints;
  final int minimumPaymentMinor;

  /// False for a loan from family or friends.
  final bool isFormal;

  /// How the rate is charged.
  final InterestMethod interestMethod;
}
