import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/core/money/rate_text.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/savings/account_rate.dart';
import 'package:pesaclarity/src/domain/savings/interest_estimate.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  test('a month at a money market yield, before and after 15% tax', () {
    final estimate = MonthlyEstimate(balanceMinor: 12000000, basisPoints: 1120);
    expect(estimate.grossMinor, 112000);
    expect(estimate.taxMinor, 16800);
    expect(estimate.netMinor, 95200);
  });

  test('nothing held earns nothing', () {
    expect(MonthlyEstimate(balanceMinor: 0, basisPoints: 1120).grossMinor, 0);
  });

  test('a fixed deposit paid at maturity', () {
    final terms = FixedDepositTerms(
      amountMinor: 20000000,
      basisPoints: 1050,
      start: CalendarDate(2026, 12, 1),
      termMonths: 6,
    );
    expect(terms.maturity, CalendarDate(2027, 6, 1));
    expect(terms.interestMinor, 1050000);
    expect(terms.taxMinor, 157500);
    expect(terms.backAtMaturityMinor, 20892500);
  });

  test('a fixed deposit paying monthly gives back the amount', () {
    final terms = FixedDepositTerms(
      amountMinor: 20000000,
      basisPoints: 1050,
      start: CalendarDate(2026, 8, 31),
      termMonths: 6,
      paidMonthly: true,
    );
    expect(terms.maturity, CalendarDate(2027, 2, 28));
    expect(terms.monthlyInterestMinor, 175000);
    expect(terms.backAtMaturityMinor, 20000000);
  });

  test('a variable yield has no terms', () {
    final rate = AccountRate(basisPoints: 1120, setAt: DateTime.utc(2026));
    expect(rate.termsOn(100), isNull);
  });

  test('fixed deposits are savings, out of On hand', () {
    expect(savingsAccountTypes, contains(AccountType.fixedDeposit));
  });

  test('rates read and show as typed', () {
    expect(rateFrom('11.2'), 1120);
    expect(rateFrom(''), 0);
    expect(rateFrom('abc'), isNull);
    expect(rateFieldText(1050), '10.5');
    expect(ratePercent(1120), '11.2%');
    expect(ratePercent(1300), '13%');
  });
}
