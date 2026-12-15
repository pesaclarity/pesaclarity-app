import '../time/calendar.dart';
import 'savings_withholding.dart';
import 'tax_obligations.dart';
import 'tax_pack.dart';

export 'tax_obligations.dart' show IncomeClass;

/// One statutory figure the app works with (doc 15 §D): named, dated and
/// versioned. None is verified against KRA: each is shown with "Verify
/// with KRA", and a later value is a new rule from its own date, so an
/// update never rewrites an earlier period.
class StatutoryRule {
  const StatutoryRule({
    required this.key,
    required this.name,
    required this.value,
    required this.effectiveFrom,
    required this.version,
    required this.source,
    this.effectiveTo,
  });

  final String key;
  final String name;

  /// As shown, such as `5%` or `KES 24,000 a month`.
  final String value;
  final CalendarDate effectiveFrom;

  /// The last day it applies; null while current.
  final CalendarDate? effectiveTo;
  final int version;
  final String source;

  /// Every rule here is a working assumption (doc 15 §D approval).
  bool get verified => false;
  String get note =>
      'Not verified against KRA. Verify with KRA or a tax '
      'adviser.';

  bool appliesOn(CalendarDate day) =>
      !day.isBefore(effectiveFrom) &&
      (effectiveTo == null || !day.isAfter(effectiveTo!));
}

/// Whether income of [kind] can be under Turnover Tax. Professional fees
/// are excluded (owner brief 2026-12-15); rent has its own regime. Verify
/// with KRA.
bool totEligible(IncomeClass kind) => switch (kind) {
  IncomeClass.goods || IncomeClass.other => true,
  IncomeClass.professional || IncomeClass.rent => false,
};

/// The Kenyan rules in force on [day], from [pack] and the named savings
/// constants, each marked "verify with KRA". Never an eTIMS number, a QR
/// code or a KRA authorisation: those come only from KRA's own systems.
List<StatutoryRule> kenyanRules(TaxPack pack, CalendarDate day) {
  final from = pack.rulesAsOf;
  final v = pack.version;
  String src(String key, String fallback) => pack.sources[key] ?? fallback;
  final rules = [
    StatutoryRule(
      key: 'tot',
      name: 'Turnover Tax on gross sales',
      value:
          '${rateText(pack.turnoverRate)} for yearly sales above '
          'KES ${_kes(pack.turnoverFromMinor)} up to '
          'KES ${_kes(pack.turnoverUpToMinor)}; not for consultancy '
          'or professional income',
      effectiveFrom: from,
      version: v,
      source: src('turnoverTax', 'Income Tax Act s.12C'),
    ),
    StatutoryRule(
      key: 'vat',
      name: 'VAT',
      value:
          '${rateText(pack.vatRate)}; register from yearly sales of '
          'KES ${_kes(pack.vatRegisterFromMinor)}',
      effectiveFrom: from,
      version: v,
      source: src('vat', 'VAT Act 2013'),
    ),
    StatutoryRule(
      key: 'wht-professional',
      name: 'Withholding on professional and consultancy fees (resident)',
      value:
          '${rateText(pack.withholdingRate)} of the fee, credited against '
          'income tax with its certificate',
      effectiveFrom: from,
      version: v,
      source: src('withholding', 'Income Tax Act, Third Schedule'),
    ),
    StatutoryRule(
      key: 'wht-professional-threshold',
      name: 'Withholding threshold on professional fees',
      value:
          'None on KES ${_kes(pack.withholdingExemptMonthlyUpToMinor)} '
          'or less a month to one payee',
      effectiveFrom: from,
      version: v,
      source: src('withholding', 'Income Tax Act s.35'),
    ),
    StatutoryRule(
      key: 'wht-interest',
      name: 'Withholding on interest (resident)',
      value: '${rateText(SavingsWithholding.residentInterest)}, final',
      effectiveFrom: from,
      version: v,
      source: 'Income Tax Act, Third Schedule',
    ),
    StatutoryRule(
      key: 'wht-sacco',
      name: 'Withholding on SACCO dividends and interest',
      value: rateText(SavingsWithholding.saccoDividend),
      effectiveFrom: from,
      version: v,
      source: 'Income Tax Act, Third Schedule',
    ),
    StatutoryRule(
      key: 'instalments',
      name: 'Instalment tax',
      value:
          'Quarterly on the ${pack.instalmentDay}th of months '
          '${pack.instalmentMonths.join(', ')} once the year\'s tax is above '
          'KES ${_kes(pack.instalmentsFromTaxMinor)}',
      effectiveFrom: from,
      version: v,
      source: src('instalments', 'Income Tax Act s.12'),
    ),
    StatutoryRule(
      key: 'kes',
      name: 'Currency of tax',
      value:
          'KES. Foreign income at the CBK rate of the day it is received; '
          'without a rate it is shown as needing one, never dropped',
      effectiveFrom: from,
      version: v,
      source: 'Tax Procedures Act (as understood; doc 15 §D.2.4)',
    ),
  ];
  return [
    for (final r in rules)
      if (r.appliesOn(day)) r,
  ];
}

String _kes(int minor) {
  final whole = (minor ~/ 100).toString();
  final out = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) out.write(',');
    out.write(whole[i]);
  }
  return out.toString();
}

/// Withholding credits as tax sees them: KES only (doc 15 §D). Credits in
/// another currency are counted apart as needing a rate, never converted
/// by guess.
({int kesMinor, Map<String, int> needsRate}) whtCreditsInKes(
  Iterable<({int amountMinor, String currency})> credits,
) {
  var kes = 0;
  final other = <String, int>{};
  for (final c in credits) {
    if (c.currency == 'KES') {
      kes += c.amountMinor;
    } else {
      other[c.currency] = (other[c.currency] ?? 0) + c.amountMinor;
    }
  }
  return (kesMinor: kes, needsRate: other);
}
