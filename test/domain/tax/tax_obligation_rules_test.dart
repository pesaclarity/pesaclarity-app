import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/tax/tax_estimate.dart';
import 'package:pesaclarity/src/domain/tax/tax_obligations.dart';
import 'package:pesaclarity/src/domain/tax/tax_pack.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

// Owner brief 2026-12-15 values, each "verify with KRA". Synthetic data.
void main() {
  final pack = TaxPack.fromJson(
    (jsonDecode(File('assets/tax/tax_pack.json').readAsStringSync()) as Map)
        .cast<String, Object?>(),
  );
  const m = 100; // KES 1 in minor units

  test('pack holds the owner-verified values', () {
    expect(pack.turnoverRate, 150);
    expect(pack.turnoverFromMinor, 1000000 * m);
    expect(pack.turnoverUpToMinor, 25000000 * m);
    expect(pack.vatRate, 1600);
    expect(pack.vatRegisterFromMinor, 5000000 * m);
    expect(pack.withholdingRate, 500);
    expect(pack.withholdingExemptMonthlyUpToMinor, 24000 * m);
    for (final k in ['turnoverTax', 'vat', 'withholding']) {
      expect(pack.sources[k], contains('Verify with KRA'));
    }
  });

  test('TOT: above KES 1M up to KES 25M, never professional fees', () {
    TotEligibility e(IncomeClass? c, int kes) =>
        totEligibility(incomeClass: c, yearTurnoverMinor: kes * m, pack: pack);
    expect(e(IncomeClass.goods, 1000000), TotEligibility.belowBand);
    expect(e(IncomeClass.goods, 1000001), TotEligibility.eligible);
    expect(e(IncomeClass.goods, 25000000), TotEligibility.eligible);
    expect(e(IncomeClass.goods, 25000001), TotEligibility.aboveBand);
    expect(
      e(IncomeClass.professional, 2000000),
      TotEligibility.professionalExcluded,
    );
    expect(e(IncomeClass.rent, 2000000), TotEligibility.rentExcluded);
    expect(e(null, 2000000), TotEligibility.unclassified);
    expect(
      taxKindFor(pack: pack, yearSalesMinor: 1000000 * m, services: false),
      TaxKind.belowTurnover,
    );
    expect(
      taxKindFor(pack: pack, yearSalesMinor: 25000000 * m, services: false),
      TaxKind.turnover,
    );
  });

  test('resident professional WHT: 5%, none at KES 24,000 or less', () {
    expect(residentProfessionalWht(pack, 24000 * m), 0);
    expect(residentProfessionalWht(pack, 24001 * m), 120005);
    expect(residentProfessionalWht(pack, 100000 * m), 5000 * m);
  });

  test('VAT: 16%, register from KES 5M taxable supplies', () {
    expect(vatMustRegister(pack, 4999999 * m), isFalse);
    expect(vatMustRegister(pack, 5000000 * m), isTrue);
    expect(vatOnSupplies(pack, 100000 * m), 16000 * m);
  });

  test('instalments: pack dates, shares sum to the year tax', () {
    expect(
      instalmentSchedule(pack, 2026, pack.instalmentsFromTaxMinor),
      isEmpty,
    );
    final s = instalmentSchedule(pack, 2026, 100001 * m);
    expect(s.map((i) => i.dueOn), pack.instalmentDates(2026));
    expect(s.first.period, '2026-04');
    expect(s.fold(0, (t, i) => t + i.amountMinor), 100001 * m);
    expect(s.first.dueOn, CalendarDate(2026, 4, 20));
  });
}
