import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/debts/debt.dart';
import 'package:pesaclarity/src/domain/enums.dart';

void main() {
  Debt loan({
    InterestMethod method = InterestMethod.reducing,
    int? borrowed = 12000000,
    DebtType type = DebtType.bankLoan,
  }) => Debt(
    id: 1,
    lender: 'KCB',
    type: type,
    balanceMinor: 9550000,
    annualRateBasisPoints: 1300,
    interestMethod: method,
    borrowedMinor: borrowed,
  );

  test('reducing balance: a month of the rate on what is owed', () {
    // 95,500 x 13% / 12 = 1,034.58, to the whole shilling.
    expect(loan().suggestedMonthlyInterest(), 103500);
    expect(loan().interestBase, 9550000);
  });

  test('flat rate: a month of the rate on the amount first borrowed', () {
    // 120,000 x 13% / 12 = 1,300.
    final flat = loan(method: InterestMethod.flat);
    expect(flat.interestBase, 12000000);
    expect(flat.suggestedMonthlyInterest(), 130000);
  });

  test('flat rate with nothing kept of the amount borrowed uses what is '
      'owed', () {
    final flat = loan(method: InterestMethod.flat, borrowed: null);
    expect(flat.suggestedMonthlyInterest(), 103500);
  });

  test('family loans suggest no interest', () {
    expect(loan(type: DebtType.family).suggestedMonthlyInterest(), 0);
  });

  test('loans read as reducing balance unless set', () {
    expect(
      Debt(
        id: 2,
        lender: 'X',
        type: DebtType.bankLoan,
        balanceMinor: 1,
      ).interestMethod,
      InterestMethod.reducing,
    );
  });
}
