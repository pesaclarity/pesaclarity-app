// E10: a row the person hid from totals (decision 0036: "counts in no
// total, its fee neither") still counts in Your year's money in and money
// out, because ledgerInOf/ledgerOutOf ignore hiddenFromTotals.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_role.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/domain/wrapped/year_figures.dart';

import '../test/domain/fixtures.dart';

void main() {
  test('a hidden dinner the office paid back counts in no Your-year total',
      () {
    final dinner = LedgerEntry(
      id: 1,
      accountId: 1,
      occurredAt: eat(2026, 11, 5),
      amountMinor: kes(3200),
      direction: TransactionDirection.outflow,
      kind: TransactionKind.till,
      feeMinor: kes(13),
      hiddenFromTotals: true,
    );
    final payBack = LedgerEntry(
      id: 2,
      accountId: 1,
      occurredAt: eat(2026, 11, 8),
      amountMinor: kes(3200),
      direction: TransactionDirection.inflow,
      kind: TransactionKind.received,
      hiddenFromTotals: true,
    );
    expect(roleOf(dinner), LedgerRole.leftOut);
    final year = YearFigures.of(
      [dinner, payBack],
      from: CalendarDate(2026, 1, 1),
      to: CalendarDate(2027, 1, 1),
    );
    expect(
      (year.inMinor, year.outMinor),
      (0, 0),
      reason: 'Your year in ${year.inMinor / 100}, out ${year.outMinor / 100}',
    );
  });
}
