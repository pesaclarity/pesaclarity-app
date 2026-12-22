// Audit D5: automatic Fuliza repayment, with no message, counts on every
// path. The D5 group is moved from test_audit/d_fuliza_core_test.dart
// unchanged once fixed; the rest guard the fix. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/debts/fuliza_tracker.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../helpers/fuliza_audit.dart';

void main() {
  group('D5 paths that read only Fuliza messages miss automatic repayment', () {
    // Draw 1,000 (+10). Salary 5,000 arrives; M-Pesa keeps 1,010 and
    // reports 3,990. No repayment message (only the salary's).
    final entries = [
      msg(1, eat(2026, 10, 3, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 3, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
      msg(
        3,
        eat(2026, 10, 3, 15),
        kes(5000),
        into: true,
        kind: TransactionKind.received,
        balance: kes(3990),
      ),
    ];
    test('the walk/journal agree Fuliza is repaid', () {
      expect(owedIn(journal(entries)), 0);
    });
    test('FulizaTracker (Debts screen) agrees nothing is owed', () {
      final tracker = FulizaTracker.of(
        entries,
        asOf: CalendarDate(2026, 10, 31),
      );
      expect(tracker.outstandingMinor, 0);
      expect(tracker.daysOverdrawnIn(YearMonth(2026, 10)), 1);
    });
    test('LedgerTotals counts the 1,000 repaid as debt repayment', () {
      final totals = LedgerTotals.of(
        entries,
        from: eat(2026, 10, 1, 0),
        to: eat(2026, 11, 1, 0),
      );
      expect(totals.debtRepaymentMinor, kes(1000));
    });
  });

  group('D5 the fix holds with the journal, and counts a repayment once', () {
    final october = (from: eat(2026, 10, 1, 0), to: eat(2026, 11, 1, 0));
    final auto = [
      msg(1, eat(2026, 10, 3, 9), kes(1000), balance: 0),
      draw(2, eat(2026, 10, 3, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
      msg(
        3,
        eat(2026, 10, 3, 15),
        kes(5000),
        into: true,
        kind: TransactionKind.received,
        balance: kes(3990),
      ),
    ];
    // The same, with M-Pesa's repayment message for the 1,010.
    final withMessage = [
      ...auto,
      repayment(4, eat(2026, 10, 3, 15, 0, 5), kes(1010), balance: kes(3990)),
    ];

    test('journal path: the 1,000 repaid by M-Pesa is debt repayment', () {
      final totals = LedgerTotals.of(
        auto,
        from: october.from,
        to: october.to,
        journal: JournalBalances(journal(auto)),
      );
      expect(totals.debtRepaymentMinor, kes(1000));
    });

    test('a repayment message is not counted again with its money in', () {
      for (final journalled in [false, true]) {
        final totals = LedgerTotals.of(
          withMessage,
          from: october.from,
          to: october.to,
          journal: journalled ? JournalBalances(journal(withMessage)) : null,
        );
        expect(totals.debtRepaymentMinor, kes(1000), reason: '$journalled');
      }
    });

    test('the tracker reads a repayment message the same', () {
      final tracker = FulizaTracker.of(
        withMessage,
        asOf: CalendarDate(2026, 10, 31),
      );
      expect(tracker.outstandingMinor, 0);
      expect(tracker.daysOverdrawnIn(YearMonth(2026, 10)), 1);
    });
  });
}
