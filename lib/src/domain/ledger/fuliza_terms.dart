import '../time/calendar.dart';

/// How close Fuliza's messages come to the payments and money in they
/// belong to. Matching windows only: they never decide what anything cost.
class FulizaWindows {
  const FulizaWindows({required this.fundedWithin, required this.repaidWithin});

  /// A draw this soon after a reported balance funded the payment that
  /// reported it, so that balance already holds the draw.
  final Duration fundedWithin;

  /// How far apart a repayment message and the money in it was taken from
  /// can be and still be one event.
  final Duration repaidWithin;
}

/// The matching windows the balance walk uses.
const fulizaWindows = FulizaWindows(
  fundedWithin: Duration(minutes: 10),
  repaidWithin: Duration(minutes: 30),
);

/// One band of a Fuliza price list: what applies while what is owed is at
/// least [fromOwedMinor] and, when [untilOwedMinor] is set, at most it.
class FulizaBand {
  const FulizaBand({
    required this.fromOwedMinor,
    this.untilOwedMinor,
    required this.accessFeeBasisPoints,
    required this.dailyChargeBasisPoints,
    required this.minimumDailyChargeMinor,
  });

  final int fromOwedMinor;
  final int? untilOwedMinor;

  /// The access fee on each draw, in basis points of the amount drawn.
  final int accessFeeBasisPoints;

  /// The daily charge on what is owed, in basis points a day.
  final int dailyChargeBasisPoints;

  /// The least daily charge, in minor units.
  final int minimumDailyChargeMinor;

  bool holds(int owedMinor) =>
      owedMinor >= fromOwedMinor &&
      (untilOwedMinor == null || owedMinor <= untilOwedMinor!);
}

/// One version of Fuliza's price list: in force from [effectiveFrom] until
/// the next version starts (audit D2, D8).
///
/// [source] says where its figures come from. Only a [verified] version
/// may explain a charge: with none in force on a day, what a Fuliza figure
/// holds beyond the debt stays unexplained (Not yet sorted), never a
/// charge, and no fee is ever estimated from it.
class FulizaRuleVersion {
  const FulizaRuleVersion({
    required this.version,
    required this.effectiveFrom,
    required this.bands,
    required this.source,
    required this.verified,
  });

  final int version;
  final CalendarDate effectiveFrom;
  final List<FulizaBand> bands;
  final String source;
  final bool verified;

  FulizaBand? bandFor(int owedMinor) {
    for (final b in bands) {
      if (b.holds(owedMinor)) return b;
    }
    return null;
  }

  /// The most daily charges [days] days of owing [owedMinor] can hold: at
  /// least one day's. Null when no band covers [owedMinor].
  int? chargeAllowance(int owedMinor, int days) {
    final band = bandFor(owedMinor);
    if (band == null) return null;
    final perDay = owedMinor * band.dailyChargeBasisPoints ~/ _basis;
    final least = band.minimumDailyChargeMinor;
    return (days < 1 ? 1 : days) * (perDay < least ? least : perDay);
  }
}

/// Fuliza's price lists, oldest first: the one place the app keeps what
/// Fuliza charges.
class FulizaRules {
  FulizaRules(Iterable<FulizaRuleVersion> versions)
    : versions = List.unmodifiable(
        List<FulizaRuleVersion>.of(versions)
          ..sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom)),
      );

  final List<FulizaRuleVersion> versions;

  /// The version in force on [day], verified or not; null before the first.
  FulizaRuleVersion? on(CalendarDate day) {
    FulizaRuleVersion? found;
    for (final v in versions) {
      if (v.effectiveFrom.isAfter(day)) break;
      found = v;
    }
    return found;
  }

  /// The version in force on [day] when it is [FulizaRuleVersion.verified];
  /// null otherwise.
  FulizaRuleVersion? verifiedOn(CalendarDate day) {
    final v = on(day);
    return v != null && v.verified ? v : null;
  }

  /// The most daily charges a verified price list allows on [owedMinor]
  /// for [days] days, as in force on [day]: zero when none is, so nothing
  /// counts as a daily charge.
  int chargeAllowance(int owedMinor, int days, {required CalendarDate day}) =>
      verifiedOn(day)?.chargeAllowance(owedMinor, days) ?? 0;

  /// The daily charges a Fuliza repayment on [day] that paid [excessMinor]
  /// beyond what was owed can be taken to hold (audit D1, D2, D7): none
  /// for one added by hand ([manual]), none when no Fuliza debt was [seen]
  /// before it (it repaid debt from before the records), none unless its
  /// message [stated] what is left, none when no verified price list is in
  /// force on [day], and never more than that list allows on [owedMinor]
  /// for the [days] since the debt was last known ([days] is null when it
  /// never was). The rest is unexplained.
  int repaymentCharges({
    required int excessMinor,
    required int owedMinor,
    required int? days,
    required bool seen,
    required bool stated,
    required bool manual,
    required CalendarDate day,
  }) {
    if (excessMinor <= 0 || !seen || !stated || manual || days == null) {
      return 0;
    }
    final allowed = chargeAllowance(owedMinor, days, day: day);
    return excessMinor < allowed ? excessMinor : allowed;
  }
}

const _basis = 10000;

/// Fuliza's price lists as the app knows them.
///
/// Version 1 holds the figures earlier versions of the app assumed. No
/// provider document for them is in the app, so it is not verified: it
/// explains no charge and estimates no fee. Add a verified version, with
/// its source, to let daily charges be read from M-Pesa's figures again.
final fulizaRules = FulizaRules([
  FulizaRuleVersion(
    version: 1,
    // Not known: it covers every record, as the figures always did.
    effectiveFrom: CalendarDate(1970, 1, 1),
    bands: const [
      FulizaBand(
        fromOwedMinor: 0,
        accessFeeBasisPoints: 100,
        dailyChargeBasisPoints: 100,
        minimumDailyChargeMinor: 100,
      ),
    ],
    source:
        'Figures earlier versions of the app assumed (1% access fee, 1% a '
        'day in daily charges, at least 1.00 a day); no provider document.',
    verified: false,
  ),
]);
