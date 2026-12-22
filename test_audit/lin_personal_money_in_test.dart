// Lineage L1 (personal): "money in" means two things.
//
// LedgerTotals.moneyInMinor (ledger_totals.dart:120-124) says it is "what
// every money in figure shows (Home, Activity, Insights, week by week,
// Ask)": income plus money from people not named yet. Insights' chart with
// "Money in" chosen sums `incomePartsOf` (spending_charts.dart:274-283),
// which is `incomeOf` on the role path: money from an unnamed sender is left
// out, and the journal is never read. For the same month and scope Home's
// Money in and Insights' Money in differ.
//
// Synthetic Personal November: a filed salary and 2,000 from a person not
// named yet.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/home/home_period.dart';
import 'package:pesaclarity/src/domain/insights/spending_charts.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../test/domain/fixtures.dart';

void main() {
  final mpesa = AccountOpening(
    id: 1,
    type: AccountType.mpesa,
    openingBalanceMinor: 0,
    openingDate: eat(2026, 10, 1, 0),
  );
  final entries = [
    inflow(
      id: 1,
      at: eat(2026, 11, 1, 9),
      amount: kes(50000),
      kind: TransactionKind.bank,
      categoryType: CategoryType.income,
      inPersonalSpace: true,
    ),
    inflow(
      id: 2,
      at: eat(2026, 11, 10, 9),
      amount: kes(2000),
      inPersonalSpace: true,
    ),
  ];
  final journal = JournalBalances.ofRecords([mpesa], entries);
  final november = YearMonth(2026, 11);

  test("Insights' Money in chart equals Home's Money in for November", () {
    final home = InOut.of(
      entries,
      DateSpan(november.firstDay, november.lastDay),
      journal: journal,
    );
    expect(home.inMinor, kes(52000), reason: 'control: Home money in');
    final chart = SpendingChart.forWindow(
      entries,
      window: ChartWindow(november.firstDay, november.next.firstDay),
      previous: ChartWindow(november.previous.firstDay, november.firstDay),
      today: CalendarDate(2026, 12, 20),
      moneyIn: true,
      journal: journal,
    );
    expect(
      chart.totalMinor,
      home.inMinor,
      reason:
          'Insights Money in ${chart.totalMinor / 100} vs Home Money in '
          '${home.inMinor / 100}',
    );
  });
}
