// Lineage L1 (personal), DB-24: for the same space, currency and days,
// Your year's money received and money out reconcile with the twelve Home
// months summed (InOut.of with the space's journal, as
// homePeriodViewProvider computes them).
//
// Owner's brief (30 Dec 2026), superseding the 23 Dec decision to keep the
// #588 ledger-level rule: Wrapped derives every figure from the shared
// ledger calculations, so the same metric, currency, period and scope give
// the same result in Wrapped, Home, Ledger, Insights and reports. The
// expected values below are the control's, worked out by hand; they did
// not change, only which rule the year follows.
//
// Synthetic Personal year: salary, spending, a bank loan, a savings
// contribution and a Fuliza draw that funds a payment, repaid later.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../domain/fixtures.dart';
import '../../helpers/wrap_ledger.dart';

final _mpesa = AccountOpening(
  id: 1,
  type: AccountType.mpesa,
  openingBalanceMinor: 0,
  openingDate: eat(2025, 12, 1, 0),
);

List<LedgerEntry> _year() => [
  // Salary, filed as income.
  inflow(
    id: 1,
    at: eat(2026, 3, 1, 9),
    amount: kes(50000),
    kind: TransactionKind.bank,
    categoryType: CategoryType.income,
    inPersonalSpace: true,
  ),
  // Groceries.
  entry(
    id: 2,
    at: eat(2026, 3, 3, 9),
    amount: kes(3000),
    inPersonalSpace: true,
  ),
  // A bank loan lands, filed under a debt category: owed back, not earned.
  inflow(
    id: 3,
    at: eat(2026, 4, 2, 9),
    amount: kes(20000),
    kind: TransactionKind.bank,
    categoryType: CategoryType.debt,
    inPersonalSpace: true,
  ),
  // Paid into savings (a savings payee): saved, not spent.
  entry(
    id: 4,
    at: eat(2026, 4, 5, 9),
    amount: kes(5000),
    kind: TransactionKind.paybill,
    categoryType: CategoryType.savings,
    inPersonalSpace: true,
  ),
  // A 1,000 payment funded by a Fuliza draw (+10 access fee) ...
  entry(
    id: 5,
    at: eat(2026, 5, 10, 9),
    amount: kes(1000),
    inPersonalSpace: true,
  ),
  entry(
    id: 6,
    at: eat(2026, 5, 10, 9, 1),
    amount: kes(1000),
    direction: TransactionDirection.inflow,
    kind: TransactionKind.fulizaDraw,
    fee: kes(10),
    inPersonalSpace: true,
  ),
  // ... repaid a week later (1,010: principal and the access fee).
  entry(
    id: 7,
    at: eat(2026, 5, 17, 9),
    amount: kes(1010),
    kind: TransactionKind.fulizaRepayment,
    inPersonalSpace: true,
  ),
];

void main() {
  final entries = _year();
  final journal = JournalBalances.ofRecords([_mpesa], entries);

  ({int inMinor, int outMinor}) homeMonthsSummed() {
    var inMinor = 0;
    var outMinor = 0;
    for (var m = 1; m <= 12; m++) {
      final month = YearMonth(2026, m);
      final sums = InOut.of(
        entries,
        DateSpan(month.firstDay, month.lastDay),
        journal: journal,
      );
      inMinor += sums.inMinor;
      outMinor += sums.outMinor;
    }
    return (inMinor: inMinor, outMinor: outMinor);
  }

  final year = wrapFigures(
    entries,
    from: CalendarDate(2026, 1, 1),
    to: CalendarDate(2027, 1, 1),
    accounts: [_mpesa],
  );

  test('control: Home months summed = salary in; spending + fee out', () {
    final home = homeMonthsSummed();
    expect(home.inMinor, kes(50000));
    expect(home.outMinor, kes(4010));
  });

  test('Your year money received is Home\'s money in', () {
    // Salary 50,000. The bank loan (20,000) and the Fuliza draw (1,000)
    // are borrowing: owed back, never money received.
    expect(year.moneyInMinor, kes(50000));
    expect(year.moneyInMinor, homeMonthsSummed().inMinor);
    expect(year.borrowedMinor, kes(20000 + 1000));
  });

  test('Your year money out is Home\'s money out', () {
    // Groceries 3,000, the 1,000 payment and the draw's 10 fee. The 5,000
    // into savings is saved, and the 1,000 principal repaid is debt paid
    // off: neither is money out.
    expect(year.moneyOutMinor, kes(4010));
    expect(year.moneyOutMinor, homeMonthsSummed().outMinor);
    expect(year.savedMinor, kes(5000));
    expect(year.debtRepaidMinor, kes(1000));
    // The draw's access fee is a financial cost: 10.
    expect(year.financialCostsMinor, kes(10));
    expect(year.ledger.fulizaChargesMinor, kes(10));
  });

  test('net cash flow and savings rate are worked out apart', () {
    // Net cash flow = 50,000 - 4,010 = 45,990 (Home's difference).
    expect(year.netCashFlowMinor, kes(45990));
    // Savings rate = 5,000 / 50,000 = 10% of income.
    expect(year.savingsRatePercent, 10);
  });
}
