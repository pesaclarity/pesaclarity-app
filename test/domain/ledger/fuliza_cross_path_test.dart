// Audit D6 (the Debts tracker): for the same Fuliza events, what is owed
// and what Fuliza charged agree on every path: the journal (Balances), the
// wallet walk (Debts), the Debts tracker, Insights, Your year and the
// month totals, with or without the journal at hand. Synthetic data only;
// every figure is worked out by hand from the events.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/books/book_account.dart';
import 'package:pesaclarity/src/domain/books/journal_balances.dart';
import 'package:pesaclarity/src/domain/debts/fuliza_tracker.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/insights/first_insight.dart';
import 'package:pesaclarity/src/domain/insights/insights_summary.dart';
import 'package:pesaclarity/src/domain/insights/leakage.dart';
import 'package:pesaclarity/src/domain/ledger/balances.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_queries.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/domain/wrapped/year_figures.dart';
import 'package:pesaclarity/src/domain/wrapped/year_ledger.dart';

import '../../helpers/fuliza_audit.dart';

LedgerEntry _in(int id, DateTime at, int amount, int balance) => msg(
  id,
  at,
  amount,
  into: true,
  kind: TransactionKind.received,
  categoryType: CategoryType.income,
  balance: balance,
);

/// The brief's example. A 1,000 payment from an empty wallet: Fuliza
/// draws 1,000 (fee 10). 3,000 arrives showing 1,990: M-Pesa silently
/// kept 1,010. A 2,490 payment: Fuliza draws 500 (fee 5), owing 505.
/// Then, with [repaid], 1,000 arrives showing 480 and M-Pesa says 520 of
/// it fully paid Fuliza.
List<LedgerEntry> _events({required bool repaid}) => [
  msg(1, eat(2026, 10, 10, 9), kes(1000), balance: 0),
  draw(2, eat(2026, 10, 10, 9, 0, 20), kes(1000), kes(10), owed: kes(1010)),
  _in(3, eat(2026, 10, 12, 8), kes(3000), kes(1990)),
  msg(4, eat(2026, 10, 15, 9), kes(2490), balance: 0),
  draw(5, eat(2026, 10, 15, 9, 0, 20), kes(500), kes(5), owed: kes(505)),
  if (repaid) ...[
    _in(6, eat(2026, 10, 18, 8), kes(1000), kes(480)),
    repayment(
      7,
      eat(2026, 10, 18, 8, 0, 5),
      kes(520),
      balance: kes(480),
      owed: 0,
    ),
  ],
];

void main() {
  final october = YearMonth(2026, 10);
  final from = october.startInstant;
  final to = october.endInstant;
  final end = eat(2026, 11, 1, 0);

  for (final (repaid, owed, wallet, unexplained) in [
    // 1,010 and 505 came off what was owed; 520 - 505 = 15 the repayment
    // paid beyond the debt, which no verified price list explains.
    (true, 0, kes(480), kes(15)),
    // Still owing the second draw and its fee.
    (false, kes(505), 0, 0),
  ]) {
    group(repaid ? 'repaid in full' : 'still owed', () {
      final entries = _events(repaid: repaid);
      // Charged: the two access fees the draw messages printed, 10 + 5.
      final charged = kes(15);
      final j = journal(entries);
      final balances = JournalBalances(j);

      test('the journal (Balances)', () {
        expect(owedIn(j), owed);
        expect(balances.fulizaOwedAt(mpesa, at: end), owed);
        expect(posted(j, const BookAccount.money(1)), wallet);
        expect(chargesIn(j), charged);
        expect(notYetSortedIn(j), unexplained);
      });

      test('the wallet walk (Debts)', () {
        final walk = WalletWalk.of(mpesa, entries);
        expect(walk.fuliza.owedMinor, owed);
      });

      test('the Debts tracker', () {
        final tracker = FulizaTracker.of(
          entries,
          asOf: CalendarDate(2026, 10, 31),
        );
        expect(tracker.outstandingMinor, owed);
        final month = tracker.month(october);
        expect(month.usage.feesMinor, charged);
        expect(month.usage.drawsMinor, kes(1500));
        expect(month.usage.drawCount, 2);
      });

      test('Insights, with and without the journal', () {
        for (final j in [null, balances]) {
          final leak = LeakageBreakdown.of(
            entries,
            from: from,
            to: to,
            journal: j,
          );
          expect(leak.fulizaMinor, charged, reason: 'journal: ${j != null}');
          expect(
            FirstInsight.of(
              entries,
              from: from,
              to: to,
              journal: j,
            ).fulizaFeesMinor,
            charged,
          );
          expect(
            InsightsSummary.of(
              entries,
              month: october,
              journal: j,
            ).current.leakage.fulizaMinor,
            charged,
          );
        }
      });

      test('Your year', () {
        // Through the shared query layer, as the story reads it.
        final queries = LedgerQueries(
          LedgerSnapshot(generation: 0, journal: balances, books: j),
          history: entries,
          accounts: [mpesa],
        );
        final from = CalendarDate(2026, 1, 1);
        final to = CalendarDate(2027, 1, 1);
        final year = YearFigures.of(
          entries,
          ledger: YearLedger.read(
            queries,
            entries,
            spaceId: 'personal',
            from: from,
            to: to,
          ),
          coverage: YearCoverage.of(
            [for (final e in entries) e.date],
            from: from,
            to: to,
          ),
          journal: balances,
        );
        expect(year.ledger.fulizaChargesMinor, charged);
        expect(year.totals.feesMinor, charged);
        expect(year.fulizaDraws, 2);
        // Borrowing is never money received.
        expect(year.borrowedMinor, kes(1500));
      });

      test('month totals, with and without the journal', () {
        for (final j in [null, balances]) {
          final totals = LedgerTotals.of(
            entries,
            from: from,
            to: to,
            journal: j,
          );
          expect(totals.feesMinor, charged, reason: 'journal: ${j != null}');
          // What came off the 1,500 drawn: all of it once repaid, the
          // first draw's 1,000 otherwise.
          expect(
            totals.debtRepaymentMinor,
            repaid ? kes(1500) : kes(1000),
            reason: 'journal: ${j != null}',
          );
        }
      });
    });
  }
}
