import '../time/calendar.dart';
import 'tax_pack.dart';

/// What a tax obligation is for (doc 15 §D.2.1).
enum ObligationKind { tot, vat, instalment, income, wht }

/// What kind of income a category holds, for TOT eligibility (§D.2.3).
/// Asked of the person; never defaulted.
enum IncomeClass {
  professional('Professional or consulting fees'),
  rent('Rent'),
  goods('Sales of goods'),
  other('Something else');

  const IncomeClass(this.label);

  final String label;
}

/// An obligation still open: what it was computed as, less what is
/// allocated to it.
class OpenObligation {
  const OpenObligation({
    required this.id,
    required this.period,
    required this.dueOn,
    required this.leftMinor,
  });

  final int id;
  final String period;
  final CalendarDate dueOn;
  final int leftMinor;
}

/// A suggested split of one KRA payment.
class AllocationSuggestion {
  const AllocationSuggestion(this.parts, this.creditMinor);

  /// Obligation id to amount, oldest due first.
  final Map<int, int> parts;

  /// What is left over: kept as a credit, never dropped.
  final int creditMinor;
}

/// Suggests how [paymentMinor] pays [open]: the oldest due first, each up
/// to what is left on it (never by the month it was paid in, TX-05). What
/// is over stays as a credit (TX-10). Only a suggestion: the person
/// confirms it.
AllocationSuggestion suggestAllocation(
  int paymentMinor,
  Iterable<OpenObligation> open,
) {
  if (paymentMinor <= 0) {
    throw ArgumentError.value(paymentMinor, 'paymentMinor', 'must be > 0');
  }
  final ordered = [...open.where((o) => o.leftMinor > 0)]
    ..sort((a, b) {
      final byDue = a.dueOn.compareTo(b.dueOn);
      return byDue != 0 ? byDue : a.id.compareTo(b.id);
    });
  var left = paymentMinor;
  final parts = <int, int>{};
  for (final o in ordered) {
    if (left == 0) break;
    final take = o.leftMinor < left ? o.leftMinor : left;
    parts[o.id] = take;
    left -= take;
  }
  return AllocationSuggestion(parts, left);
}

/// Why income can or cannot be under Turnover Tax (TX-01).
enum TotEligibility {
  eligible,
  unclassified,
  professionalExcluded,
  rentExcluded,
  belowBand,
  aboveBand,
}

/// TOT eligibility from the income class and the year's turnover: not for
/// professional fees; only above [TaxPack.turnoverFromMinor] up to and
/// including [TaxPack.turnoverUpToMinor] (owner brief 2026-12-15). An
/// unclassed income is asked, never assumed. Verify with KRA.
TotEligibility totEligibility({
  required IncomeClass? incomeClass,
  required int yearTurnoverMinor,
  required TaxPack pack,
}) {
  switch (incomeClass) {
    case null:
      return TotEligibility.unclassified;
    case IncomeClass.professional:
      return TotEligibility.professionalExcluded;
    case IncomeClass.rent:
      return TotEligibility.rentExcluded;
    case IncomeClass.goods || IncomeClass.other:
      break;
  }
  if (yearTurnoverMinor <= pack.turnoverFromMinor) {
    return TotEligibility.belowBand;
  }
  if (yearTurnoverMinor > pack.turnoverUpToMinor) {
    return TotEligibility.aboveBand;
  }
  return TotEligibility.eligible;
}

/// Withholding on a resident's professional fees from one payer in a
/// month: none at or below the monthly exemption, else the pack's rate on
/// the whole fee. KES only. Verify with KRA.
int residentProfessionalWht(TaxPack pack, int monthFeesKesMinor) =>
    monthFeesKesMinor <= pack.withholdingExemptMonthlyUpToMinor
    ? 0
    : applyRate(monthFeesKesMinor, pack.withholdingRate);

/// Whether yearly taxable supplies of [yearTaxableKesMinor] reach the VAT
/// registration line. Verify with KRA.
bool vatMustRegister(TaxPack pack, int yearTaxableKesMinor) =>
    yearTaxableKesMinor >= pack.vatRegisterFromMinor;

/// Output VAT on [taxableKesMinor] of supplies at the pack's rate. Input
/// VAT is not tracked, so this is what is charged, not what is owed.
int vatOnSupplies(TaxPack pack, int taxableKesMinor) =>
    applyRate(taxableKesMinor, pack.vatRate);

/// One instalment the year's estimated tax splits into.
typedef Instalment = ({String period, CalendarDate dueOn, int amountMinor});

/// The instalments of [year] for an estimated year's tax of
/// [yearTaxKesMinor]: equal shares on the pack's dates (the remainder on
/// the last), none when the tax is not above the pack's line. Verify with
/// KRA.
List<Instalment> instalmentSchedule(
  TaxPack pack,
  int year,
  int yearTaxKesMinor,
) {
  if (yearTaxKesMinor <= pack.instalmentsFromTaxMinor) return const [];
  final dates = pack.instalmentDates(year);
  final share = yearTaxKesMinor ~/ dates.length;
  return [
    for (var i = 0; i < dates.length; i++)
      (
        period: '$year-${dates[i].month.toString().padLeft(2, '0')}',
        dueOn: dates[i],
        amountMinor: i == dates.length - 1
            ? yearTaxKesMinor - share * (dates.length - 1)
            : share,
      ),
  ];
}
