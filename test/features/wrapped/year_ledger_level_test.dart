// Lineage L1 (personal): "Your year" (YearFigures, lib/src/domain/wrapped/
// year_figures.dart) counts at the transaction level (`ledgerInOf` /
// `ledgerOutOf`), not from the journal or the money rules Home uses. For the
// same space, currency and days, its money in and out must reconcile with
// the twelve Home months summed (InOut.of with the space's journal, as
// homePeriodViewProvider computes them).
//
// Owner decision (23 Dec 2026): Your year keeps the #588 rule (every
// inflow, whatever its label), so the year tests below assert that rule.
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
import 'package:pesaclarity/src/domain/wrapped/year_figures.dart';

import '../../domain/fixtures.dart';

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

  final year = YearFigures.of(
    entries,
    from: CalendarDate(2026, 1, 1),
    to: CalendarDate(2027, 1, 1),
  );

  test('control: Home months summed = salary in; spending + fee out', () {
    final home = homeMonthsSummed();
    expect(home.inMinor, kes(50000));
    expect(home.outMinor, kes(4010));
  });

  test('Your year money in counts every inflow (the #588 rule)', () {
    // Owner decision (23 Dec 2026): Your year keeps the #588 rule — every inflow, whatever its label — and does not reconcile with Home's months.
    // Salary 50,000, the bank loan 20,000 and the Fuliza draw 1,000.
    expect(
      year.inMinor,
      kes(71000),
      reason:
          'Your year in ${year.inMinor / 100} vs Σ Home months '
          '${homeMonthsSummed().inMinor / 100}: the loan and the Fuliza draw '
          'count as money in',
    );
  });

  test('Your year money out counts every outflow (the #588 rule)', () {
    // Owner decision (23 Dec 2026): Your year keeps the #588 rule — every inflow, whatever its label — and does not reconcile with Home's months.
    // Groceries 3,000, savings 5,000, the 1,000 payment, the 1,010
    // repayment and the draw's 10 fee.
    expect(
      year.outMinor,
      kes(10020),
      reason:
          'Your year out ${year.outMinor / 100} vs Σ Home months '
          '${homeMonthsSummed().outMinor / 100}: savings, Fuliza principal '
          'and the draw fee as money out',
    );
  });

  test(
    'Your year "kept" share reflects income less spending, not cash flow',
    () {
      // Kept = (in - out) / in on the year card. With journal figures
      // (50,000 in, 4,010 out) it is 91%; Your year reports a different share.
      final home = homeMonthsSummed();
      final keptHome = (home.inMinor - home.outMinor) * 100 ~/ home.inMinor;
      final keptYear = (year.inMinor - year.outMinor) * 100 ~/ year.inMinor;
      expect(keptHome, 91, reason: 'control: Home months summed');
      // Owner decision (23 Dec 2026): Your year keeps the #588 rule — every inflow, whatever its label — and does not reconcile with Home's months.
      expect(keptYear, 85);
    },
  );
}
