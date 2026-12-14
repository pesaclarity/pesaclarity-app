import '../time/calendar.dart';

/// A repayment as the app holds it, for reconciling a loan against the
/// lender's statement (audit N02).
class ReconciledRepayment {
  const ReconciledRepayment({
    required this.date,
    required this.amountMinor,
    this.interestPartMinor,
  });

  final CalendarDate date;
  final int amountMinor;

  /// The interest part the person recorded; null reads as all principal.
  final int? interestPartMinor;

  /// What came off the principal: the amount less its interest part,
  /// never below zero.
  int get principalMinor {
    final interest = interestPartMinor ?? 0;
    final clamped = interest < 0
        ? 0
        : (interest > amountMinor ? amountMinor : interest);
    return amountMinor - clamped;
  }
}

/// How the app's balance compares with the lender's.
enum LoanGapKind {
  /// The balances agree.
  matched,

  /// The lender says more is owed: interest or charges the app never
  /// recorded. The person may record one dated interest adjustment.
  lenderHigher,

  /// The lender says less is owed: a repayment is probably missing from
  /// the app, or an interest part was recorded too high. Never an interest
  /// adjustment; the person must find the cause.
  lenderLower,
}

/// The single dated interest adjustment the owner approved for closing a
/// [LoanGapKind.lenderHigher] gap: it is interest expense on [date] and
/// adds to what is owed. Past repayments are never changed.
class InterestAdjustment {
  const InterestAdjustment._({
    required this.date,
    required this.amountMinor,
    required this.reason,
  });

  final CalendarDate date;
  final int amountMinor;
  final String reason;
}

/// The app's balance for a loan against the balance on a lender's
/// statement at a date, and the gap between them. Nothing here is guessed
/// or applied: the person sees the gap and decides.
class LoanReconciliation {
  /// Reconciles from [openingMinor] owed on [openingDate] (the starting
  /// balance, or a balance confirmed earlier) to [lenderBalanceMinor] on
  /// [statementDate], over [repayments]. Only repayments after
  /// [openingDate] and on or before [statementDate] count, and only their
  /// principal parts reduce what is owed.
  factory LoanReconciliation({
    required int openingMinor,
    required CalendarDate openingDate,
    required int lenderBalanceMinor,
    required CalendarDate statementDate,
    required Iterable<ReconciledRepayment> repayments,
  }) {
    if (statementDate.isBefore(openingDate)) {
      throw ArgumentError.value(
        statementDate,
        'statementDate',
        'is before the opening date',
      );
    }
    if (lenderBalanceMinor < 0) {
      throw ArgumentError.value(
        lenderBalanceMinor,
        'lenderBalanceMinor',
        'is negative',
      );
    }
    final counted = [
      for (final r in repayments)
        if (r.date.isAfter(openingDate) && !r.date.isAfter(statementDate)) r,
    ];
    final principal = counted.fold(0, (s, r) => s + r.principalMinor);
    final interest = counted.fold(
      0,
      (s, r) => s + (r.amountMinor - r.principalMinor),
    );
    return LoanReconciliation._(
      appBalanceMinor: openingMinor - principal,
      lenderBalanceMinor: lenderBalanceMinor,
      statementDate: statementDate,
      repaymentsCounted: counted.length,
      recordedInterestMinor: interest,
    );
  }

  const LoanReconciliation._({
    required this.appBalanceMinor,
    required this.lenderBalanceMinor,
    required this.statementDate,
    required this.repaymentsCounted,
    required this.recordedInterestMinor,
  });

  /// What the app says is owed on [statementDate]. Can be negative when
  /// recorded principal exceeds the opening balance.
  final int appBalanceMinor;
  final int lenderBalanceMinor;
  final CalendarDate statementDate;
  final int repaymentsCounted;

  /// Interest already recorded on the counted repayments.
  final int recordedInterestMinor;

  /// Lender's balance less the app's: positive when the lender says more
  /// is owed.
  int get gapMinor => lenderBalanceMinor - appBalanceMinor;

  LoanGapKind get kind => gapMinor == 0
      ? LoanGapKind.matched
      : gapMinor > 0
      ? LoanGapKind.lenderHigher
      : LoanGapKind.lenderLower;

  /// The one interest adjustment that closes a [LoanGapKind.lenderHigher]
  /// gap, dated the statement day, with the person's [reason]. Refused
  /// (ArgumentError) without a reason, and (StateError) for any other gap.
  InterestAdjustment adjustment({required String reason}) {
    final clean = reason.trim();
    if (clean.isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'is empty');
    }
    if (kind != LoanGapKind.lenderHigher) {
      throw StateError(
        'Only a gap where the lender says more is owed can be interest.',
      );
    }
    return InterestAdjustment._(
      date: statementDate,
      amountMinor: gapMinor,
      reason: clean,
    );
  }
}
