// Audit N04: savings estimates. Withholding by product, daily compounding
// for money market funds, actual/365 for fixed deposits, one rounding rule,
// and estimates never counted as income.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/savings/interest_estimate.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  test('withholding is a named rate per product', () {
    expect(withholdingBasisPoints, SavingsWithholding.residentInterest);
    expect(withholdingOn(100000), 15000);
    expect(
      withholdingOn(100000, basisPoints: SavingsWithholding.saccoDividend),
      5000,
    );
    expect(
      withholdingOn(
        100000,
        basisPoints: SavingsWithholding.exemptInfrastructureBond,
      ),
      0,
    );
  });

  test('rounds half up to the minor unit, once', () {
    // 15% of 3 cents is 0.45: rounds down; of 7 is 1.05: rounds to 1.
    expect(withholdingOn(3), 0);
    expect(withholdingOn(10), 2); // 1.5 -> 2
  });

  test('a money market fund compounds daily, actual/365', () {
    final estimate = MonthlyEstimate.compoundedDaily(
      balanceMinor: 12000000,
      basisPoints: 1120,
    );
    // 120,000 at 11.2% for 30 days, each day's interest added to the
    // balance and rounded to the cent.
    expect(estimate.grossMinor, 110959);
    expect(estimate.taxMinor, 16644);
    expect(estimate.netMinor, 94315);
    expect(
      MonthlyEstimate.compoundedDaily(
        balanceMinor: 0,
        basisPoints: 1120,
      ).grossMinor,
      0,
    );
  });

  test('a fixed deposit can count actual days over 365', () {
    final terms = FixedDepositTerms(
      amountMinor: 20000000,
      basisPoints: 1050,
      start: CalendarDate(2026, 12, 1),
      termMonths: 6,
      dayCount: DayCount.actual365,
    );
    expect(terms.termDays, 182);
    expect(terms.interestMinor, 1047123);
    expect(terms.taxMinor, 157068);
  });

  test('a SACCO deposit withholds 5%', () {
    final terms = FixedDepositTerms(
      amountMinor: 10000000,
      basisPoints: 1200,
      start: CalendarDate(2026, 1, 1),
      termMonths: 12,
      withholdingBasisPoints: SavingsWithholding.saccoDividend,
    );
    expect(terms.interestMinor, 1200000);
    expect(terms.taxMinor, 60000);
  });

  test('estimates are never read by income, the ledger or the books', () {
    final allowed = {
      'lib/src/domain/savings/account_rate.dart',
      // Estimates at each day's rate (R-10, D-25): estimate code itself.
      'lib/src/domain/savings/rate_history.dart',
      'lib/src/features/savings/presentation/rate_fields.dart',
    };
    final users = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.endsWith('interest_estimate.dart')) continue;
      if (f.readAsStringSync().contains('savings/interest_estimate.dart') ||
          f.readAsStringSync().contains("'interest_estimate.dart'")) {
        users.add(f.path);
      }
    }
    expect(users.toSet(), allowed);
  });

  test("a savings account's estimate is read only by its Earnings", () {
    final users = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.endsWith('savings_estimate.dart')) continue;
      if (f.readAsStringSync().contains('savings_estimate.dart')) {
        users.add(f.path);
      }
    }
    expect(users, [
      'lib/src/features/savings/presentation/savings_earnings.dart',
    ]);
  });
}
