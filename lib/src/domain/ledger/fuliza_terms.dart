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
///
/// A day's charge is [dailyChargeBasisPoints] of what is owed (at least
/// [minimumDailyChargeMinor]) plus a fixed [dailyChargeMinor], with
/// [exciseBasisPoints] of excise duty added on top. The first [freeDays]
/// days of a debt cost nothing in this band.
class FulizaBand {
  const FulizaBand({
    required this.fromOwedMinor,
    this.untilOwedMinor,
    this.accessFeeBasisPoints = 0,
    this.dailyChargeBasisPoints = 0,
    this.minimumDailyChargeMinor = 0,
    this.dailyChargeMinor = 0,
    this.exciseBasisPoints = 0,
    this.freeDays = 0,
  });

  final int fromOwedMinor;
  final int? untilOwedMinor;

  /// The access fee on each draw, in basis points of the amount drawn.
  final int accessFeeBasisPoints;

  /// The daily charge on what is owed, in basis points a day.
  final int dailyChargeBasisPoints;

  /// The least daily charge from [dailyChargeBasisPoints], in minor units.
  final int minimumDailyChargeMinor;

  /// A fixed daily charge, in minor units, before excise duty.
  final int dailyChargeMinor;

  /// Excise duty added to the daily charge, in basis points of it.
  final int exciseBasisPoints;

  /// The first days of a debt (counted from the day after it started)
  /// that carry no daily charge.
  final int freeDays;

  bool holds(int owedMinor) =>
      owedMinor >= fromOwedMinor &&
      (untilOwedMinor == null || owedMinor <= untilOwedMinor!);

  /// One day's charge on [owedMinor], excise duty included.
  int dailyOn(int owedMinor) {
    final share = owedMinor * dailyChargeBasisPoints ~/ _basis;
    final base =
        (share < minimumDailyChargeMinor ? minimumDailyChargeMinor : share) +
        dailyChargeMinor;
    return base + base * exciseBasisPoints ~/ _basis;
  }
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
    this.maximumDailyChargeMinor,
    this.newDebtsOnly = false,
    this.atLeastOneDay = false,
  });

  final int version;
  final CalendarDate effectiveFrom;
  final List<FulizaBand> bands;
  final String source;
  final bool verified;

  /// The most one day can cost, excise duty included, when the provider
  /// states a cap.
  final int? maximumDailyChargeMinor;

  /// Whether it applies only to a debt started on or after
  /// [effectiveFrom]: one already owed then keeps the older price until it
  /// is cleared.
  final bool newDebtsOnly;

  /// Whether a figure on the same day the debt was last known may still
  /// hold one day's charge (the older figures' allowance for timing).
  final bool atLeastOneDay;

  FulizaBand? bandFor(int owedMinor) {
    for (final b in bands) {
      if (b.holds(owedMinor)) return b;
    }
    return null;
  }

  /// What owing [owedMinor] costs on [day], excise duty included and
  /// capped; zero on a free day of a debt started on [debtSince]. Null
  /// when no band covers [owedMinor], or when [newDebtsOnly] and the debt
  /// started before this version (or when is not known).
  int? dailyOn(int owedMinor, CalendarDate day, {CalendarDate? debtSince}) {
    final band = bandFor(owedMinor);
    if (band == null) return null;
    if (newDebtsOnly &&
        (debtSince == null || debtSince.isBefore(effectiveFrom))) {
      return null;
    }
    if (band.freeDays > 0) {
      if (debtSince == null) return null;
      final age = debtSince.daysUntil(day);
      if (age >= 1 && age <= band.freeDays) return 0;
    }
    final perDay = band.dailyOn(owedMinor);
    final cap = maximumDailyChargeMinor;
    return cap != null && perDay > cap ? cap : perDay;
  }

  /// The most daily charges [days] days of owing [owedMinor] can hold,
  /// all at this version: at least one day's when [atLeastOneDay]. Null
  /// when no band covers [owedMinor].
  int? chargeAllowance(int owedMinor, int days) {
    final band = bandFor(owedMinor);
    if (band == null) return null;
    final perDay = band.dailyOn(owedMinor);
    final cap = maximumDailyChargeMinor;
    final day = cap != null && perDay > cap ? cap : perDay;
    final counted = days < 1 ? (atLeastOneDay ? 1 : 0) : days;
    return counted * day;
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

  /// The most daily charges verified price lists allow on [owedMinor] for
  /// the [days] days up to [day], each day at the version in force on it:
  /// a day with no verified version, no band, or (for a debt started on
  /// [debtSince]) a free day or a price its debt is too old for, allows
  /// nothing. With [days] under 1, one day's on [day] when that version
  /// allows [FulizaRuleVersion.atLeastOneDay], else nothing.
  int chargeAllowance(
    int owedMinor,
    int days, {
    required CalendarDate day,
    CalendarDate? debtSince,
  }) {
    if (owedMinor <= 0) return 0;
    if (days < 1) {
      final v = verifiedOn(day);
      if (v == null || !v.atLeastOneDay) return 0;
      return v.dailyOn(owedMinor, day, debtSince: debtSince) ?? 0;
    }
    return dailyAllowances(
      owedMinor,
      days,
      day: day,
      debtSince: debtSince,
    ).fold(0, (sum, a) => sum + a);
  }

  /// What each of the [days] days up to [day] allows on [owedMinor],
  /// oldest first, as [chargeAllowance] counts them.
  List<int> dailyAllowances(
    int owedMinor,
    int days, {
    required CalendarDate day,
    CalendarDate? debtSince,
  }) {
    int on(CalendarDate d) =>
        verifiedOn(d)?.dailyOn(owedMinor, d, debtSince: debtSince) ?? 0;
    return [
      for (var back = days - 1; back >= 0; back--)
        owedMinor <= 0 ? 0 : on(day.addDays(-back)),
    ];
  }

  /// The daily charges a Fuliza repayment on [day] that paid [excessMinor]
  /// beyond what was owed can be taken to hold (audit D1, D2, D7): none
  /// for one added by hand ([manual]), none when no Fuliza debt was [seen]
  /// before it (it repaid debt from before the records), none unless its
  /// message [stated] what is left, none when no verified price list is in
  /// force, and never more than the lists allow on [owedMinor] for the
  /// [days] since the debt was last known ([days] is null when it never
  /// was), for a debt started on [debtSince]. The rest is unexplained.
  int repaymentCharges({
    required int excessMinor,
    required int owedMinor,
    required int? days,
    required bool seen,
    required bool stated,
    required bool manual,
    required CalendarDate day,
    CalendarDate? debtSince,
  }) {
    if (excessMinor <= 0 || !seen || !stated || manual || days == null) {
      return 0;
    }
    final allowed = chargeAllowance(
      owedMinor,
      days,
      day: day,
      debtSince: debtSince,
    );
    return excessMinor < allowed ? excessMinor : allowed;
  }
}

const _basis = 10000;

/// Fuliza's price lists as the app knows them.
///
/// Version 1 holds the figures earlier versions of the app assumed. No
/// provider document for them is in the app, so it is not verified: it
/// explains no charge and estimates no fee, so before 1 October 2022
/// every Fuliza gap stays unresolved. Version 2 ([fulizaTariff2022]) is
/// Safaricom's published tariff from then on.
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
    atLeastOneDay: true,
  ),
  fulizaTariff2022,
]);

/// Version 2: Safaricom's restructured Fuliza tariff, in force from
/// 1 October 2022 for a debt started on or after that day (one already
/// owed then kept the old price until cleared). Daily maintenance fee by
/// what is owed, 20% excise duty added on top, the first three days free
/// in the two lowest charged bands, at most 30.00 a day. The 1% access
/// fee on each draw is printed on its message, so it is read from there.
/// Bands are whole shillings on Safaricom's pages; anything above 100.00
/// is taken to be in the 101-500 band, and so on up.
final fulizaTariff2022 = FulizaRuleVersion(
  version: 2,
  effectiveFrom: CalendarDate(2022, 10, 1),
  newDebtsOnly: true,
  maximumDailyChargeMinor: 3000,
  bands: const [
    FulizaBand(
      fromOwedMinor: 0,
      untilOwedMinor: 10000,
      accessFeeBasisPoints: 100,
    ),
    FulizaBand(
      fromOwedMinor: 10001,
      untilOwedMinor: 50000,
      accessFeeBasisPoints: 100,
      dailyChargeMinor: 250,
      exciseBasisPoints: 2000,
      freeDays: 3,
    ),
    FulizaBand(
      fromOwedMinor: 50001,
      untilOwedMinor: 100000,
      accessFeeBasisPoints: 100,
      dailyChargeMinor: 500,
      exciseBasisPoints: 2000,
      freeDays: 3,
    ),
    FulizaBand(
      fromOwedMinor: 100001,
      untilOwedMinor: 150000,
      accessFeeBasisPoints: 100,
      dailyChargeMinor: 1800,
      exciseBasisPoints: 2000,
    ),
    FulizaBand(
      fromOwedMinor: 150001,
      untilOwedMinor: 250000,
      accessFeeBasisPoints: 100,
      dailyChargeMinor: 2000,
      exciseBasisPoints: 2000,
    ),
    FulizaBand(
      fromOwedMinor: 250001,
      untilOwedMinor: 7000000,
      accessFeeBasisPoints: 100,
      dailyChargeMinor: 2500,
      exciseBasisPoints: 2000,
    ),
  ],
  source:
      'Safaricom, fetched 23 Dec 2026: Fuliza FAQ '
      'https://www.safaricom.co.ke/media-center-landing/'
      'frequently-asked-questions/fuliza-m-pesa (last updated 19 May 2025: '
      'daily maintenance fee 0 / 2.50 / 5.00 / 18 / 20 / 25 by band, first 3 '
      'days free for 101-1,000, effective 1 Oct 2022, existing balances on '
      'the old price until cleared); press release '
      'https://www.safaricom.co.ke/media-center-landing/press-releases/'
      'safaricom-ncba-and-kcb-restructure-fuliza-with-free-daily-fees (28 '
      'Sep 2022: same table, access fee unchanged at 1%, effective 1 Oct '
      '2022); Fuliza page https://www.safaricom.co.ke/main-m-pesa/'
      'm-pesa-services/credit-and-savings/fuliza-mobile (undated: 1% '
      'access fee, the same fees with 20% excise duty added, totals 3 / 6 / '
      '21.60 / 24 / 30, no free days shown); terms '
      'https://www.safaricom.co.ke/media-center-landing/terms-and-conditions/'
      'fuliza-m-pesa-terms-conditions (last updated 2 Aug 2023: daily fee '
      'at most 30 a day). The Fuliza page shows no free days; the FAQ, the '
      'most recent dated page, does, so the free days are kept.',
  verified: true,
);
