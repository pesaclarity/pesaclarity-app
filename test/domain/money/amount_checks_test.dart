// Money values are checked at run time, not by assert: these hold in a
// release build, where asserts are compiled out. Synthetic values only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/consulting/billing/billing.dart';
import 'package:pesaclarity/src/domain/consulting/billing/fx_choice.dart';
import 'package:pesaclarity/src/domain/consulting/billing/invoice_status.dart';
import 'package:pesaclarity/src/domain/debts/debt.dart';
import 'package:pesaclarity/src/domain/debts/family_loan.dart';
import 'package:pesaclarity/src/domain/debts/payoff_plan.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/goals/goals_aside.dart';
import 'package:pesaclarity/src/domain/goals/savings_goal.dart';
import 'package:pesaclarity/src/domain/hours/engagement.dart';
import 'package:pesaclarity/src/domain/money/amount_checks.dart';
import 'package:pesaclarity/src/domain/sales/sale_parts.dart';
import 'package:pesaclarity/src/domain/savings/interest_estimate.dart';
import 'package:pesaclarity/src/domain/split/split_payment.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

final day = CalendarDate(2026, 10, 1);
final refused = throwsA(isA<InvalidAmountError>());

void main() {
  test('the checks themselves', () {
    expect(positive(1, 'x'), 1);
    expect(() => positive(0, 'x'), refused);
    expect(notNegative(0, 'x'), 0);
    expect(() => notNegative(-1, 'x'), refused);
    expect(notNegativeOrNull(null, 'x'), isNull);
    expect(() => require(false, 1, 'x', 'no'), refused);
  });

  test('consulting billing refuses bad amounts', () {
    expect(() => TimeEntry(id: 1, date: day, minutes: 0, task: 't'), refused);
    expect(
      () => DayRate(amountMinor: -1, currency: 'EUR', effectiveFrom: day),
      refused,
    );
    expect(
      () => DayRate(
        amountMinor: 6000,
        currency: 'EUR',
        effectiveFrom: day,
        minutesPerDay: 0,
      ),
      refused,
    );
    expect(() => Allocation(on: day, amountMinor: 0), refused);
    expect(() => InvoiceAccount(totalMinor: -1), refused);
    expect(() => InvoiceAccount(totalMinor: 1, graceDays: -1), refused);
  });

  test('currency codes are known ISO 4217 codes', () {
    expect(currencyCode('KES', 'c'), 'KES');
    for (final bad in ['', 'kes', 'XYZ', 'EURO']) {
      expect(() => currencyCode(bad, 'c'), refused, reason: bad);
    }
  });

  test('supplier costs, reimbursements and eTIMS documents are checked', () {
    SupplierCost cost({
      String supplier = 'Supplier A',
      int amount = 100,
      String currency = 'USD',
    }) => SupplierCost(
      supplier: supplier,
      date: day,
      amountMinor: amount,
      currency: currency,
    );
    expect(() => cost(amount: 0), refused);
    expect(() => cost(supplier: '  '), refused);
    expect(() => cost(currency: 'usd'), refused);
    expect(
      () => Reimbursement(amountMinor: -1, currency: 'EUR', costs: [cost()]),
      refused,
    );
    expect(
      () => Reimbursement(amountMinor: 100, currency: 'EURO', costs: [cost()]),
      refused,
    );
    expect(
      () => DayRate(amountMinor: 6000, currency: 'XYZ', effectiveFrom: day),
      refused,
    );
    expect(
      () => EtimsDocument(
        reference: 'KRA-1',
        date: day,
        amountMinor: 0,
        currency: 'KES',
      ),
      refused,
    );
    expect(
      () => EtimsDocument(
        reference: ' ',
        date: day,
        amountMinor: 1,
        currency: 'KES',
      ),
      refused,
    );
    expect(
      () => FxSnapshot(
        from: 'EUR',
        to: 'EUR',
        rateMicros: 1000000,
        date: day,
        source: 'manual',
      ),
      throwsA(isA<InvalidCurrencyError>()),
    );
    expect(
      () => FxSnapshot(
        from: 'EUR',
        to: 'KES',
        rateMicros: 0,
        date: day,
        source: 'manual',
      ),
      throwsA(isA<InvalidRateError>()),
    );
  });

  test('debts, goals, savings, sales and splits refuse bad amounts', () {
    expect(
      () => Debt(
        id: 1,
        lender: 'L',
        type: DebtType.values.first,
        balanceMinor: -1,
      ),
      refused,
    );
    expect(() => DebtInstalment(dueDate: day, amountMinor: 0), refused);
    expect(() => LoanPayment(date: day, amountMinor: 0), refused);
    expect(
      () => PayoffOptions(startMonth: YearMonth(2026, 10), horizonMonths: 0),
      refused,
    );
    expect(() => SavingsGoal(id: 1, name: 'G', targetMinor: 0), refused);
    expect(() => KeptAside(gapMinor: -1), refused);
    expect(
      () => FixedDepositTerms(
        amountMinor: 100,
        basisPoints: 1000,
        start: day,
        termMonths: 0,
      ),
      refused,
    );
    expect(() => SalePart(SalePaymentMethod.values.first, 0), refused);
    expect(() => TransactionPart(amountMinor: -1, categoryId: 1), refused);
    expect(() => Milestone(name: 'M', percent: 50, amountMinor: 100), refused);
  });
}
