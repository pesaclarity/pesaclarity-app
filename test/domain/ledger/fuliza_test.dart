import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_debt.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_totals.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../helpers/fuliza_rules.dart';
import '../fixtures.dart';

LedgerEntry draw(DateTime at, int amount, {int? id}) =>
    inflow(id: id, kind: TransactionKind.fulizaDraw, at: at, amount: amount);

/// A repayment; [full] when its message says nothing is left, the
/// evidence that what it paid beyond the debt was daily charges.
LedgerEntry repay(DateTime at, int amount, {int? id, bool full = true}) =>
    entry(
      id: id,
      kind: TransactionKind.fulizaRepayment,
      at: at,
      amount: amount,
      owedAfter: full ? 0 : null,
    );

void main() {
  // Charges now come from the balance walk the journal posts from (audit
  // D6), not FulizaLedger's own rule. Daily charges are read from M-Pesa's
  // figures only under a verified price list (audit D2, D8): these tests
  // use a verified test list ([verifiedTestRules]) to show how they post,
  // and the app's own, unverified list to show none is made up. A daily
  // charge posts on its own day, so it reads from [FulizaLedger.month] and
  // [FulizaLedger.dailyCharges], never from a repayment's [feeOf].
  test('the fee is what a full repayment paid beyond the draws, within '
      "Fuliza's terms", () {
    final r = repay(eat(2026, 10, 6), kes(1010));
    final entries = [draw(eat(2026, 10, 5), kes(1000)), r];
    final ledger = FulizaLedger.of(entries, rules: verifiedTestRules);
    expect(ledger.month(entries, YearMonth(2026, 10)).feesMinor, kes(10));
    expect(ledger.dailyCharges, [
      FulizaDailyCharge(CalendarDate(2026, 10, 6), kes(10)),
    ]);
    expect(ledger.principalOf(r), kes(1000));
    expect(ledger.outstandingMinor, 0);
  });

  test('with no verified price list, what a repayment paid beyond the '
      'draws is no fee', () {
    // Audit D2, D8: version 1 of the price list is not verified; only it
    // is in force here, as before 1 October 2022.
    final r = repay(eat(2026, 10, 6), kes(1010));
    final entries = [draw(eat(2026, 10, 5), kes(1000)), r];
    final ledger = FulizaLedger.of(entries, rules: unverifiedTestRules);
    expect(ledger.month(entries, YearMonth(2026, 10)).feesMinor, 0);
    expect(ledger.dailyCharges, isEmpty);
    expect(ledger.feeOf(r), 0);
    expect(ledger.principalOf(r), kes(1000));
  });

  test('partial repayments clear the draw before any fee', () {
    final r1 = repay(eat(2026, 10, 6), kes(600), full: false);
    // 1% a day on the 400 left for two days allows 8: the 5 this paid
    // beyond the draws is within it.
    final r2 = repay(eat(2026, 10, 7), kes(405));
    final entries = [
      draw(eat(2026, 10, 5, 8), kes(500)),
      draw(eat(2026, 10, 5, 9), kes(500)),
      r1,
      r2,
    ];
    final ledger = FulizaLedger.of(entries, rules: verifiedTestRules);
    expect(ledger.principalOf(r1), kes(600));
    expect(ledger.principalOf(r2), kes(400));
    expect(ledger.month(entries, YearMonth(2026, 10)).feesMinor, kes(5));
  });

  test('a draw repaid next month gives no negative fee in either month', () {
    final entries = [
      draw(eat(2026, 10, 31, 23, 30), kes(800)),
      repay(eat(2026, 11, 1, 0, 30), kes(808)),
    ];
    final ledger = FulizaLedger.of(entries, rules: verifiedTestRules);

    final october = ledger.month(entries, YearMonth(2026, 10));
    expect(october.drawsMinor, kes(800));
    expect(october.drawCount, 1);
    expect(october.repaymentsMinor, 0);
    expect(october.feesMinor, 0);

    final november = ledger.month(entries, YearMonth(2026, 11));
    expect(november.drawsMinor, 0);
    expect(november.repaymentsMinor, kes(808));
    expect(november.feesMinor, kes(8));
    expect(ledger.outstandingMinor, 0);
  });

  test('a draw still outstanding at month end leaves the fee for later', () {
    final entries = [
      draw(eat(2026, 10, 20), kes(2000)),
      repay(eat(2026, 10, 25), kes(500), full: false),
    ];
    final ledger = FulizaLedger.of(entries, rules: verifiedTestRules);
    expect(ledger.month(entries, YearMonth(2026, 10)).feesMinor, 0);
    expect(ledger.outstandingMinor, kes(1500));
  });

  test('a repayment with no earlier draw repaid debt from before the '
      'records: no fee', () {
    // Audit D1; this counted all 50 as a fee, the defect.
    final r = repay(eat(2026, 10, 1), kes(50));
    final ledger = FulizaLedger.of([r], rules: verifiedTestRules);
    expect(ledger.feeOf(r), 0);
    expect(ledger.month([r], YearMonth(2026, 10)).feesMinor, 0);
  });

  test('without a message saying nothing is left, no fee is assumed', () {
    // Audit D1b, D7: the 10 is unexplained, not a fee.
    final r = repay(eat(2026, 10, 6), kes(1010), full: false);
    final entries = [draw(eat(2026, 10, 5), kes(1000)), r];
    final ledger = FulizaLedger.of(entries, rules: verifiedTestRules);
    expect(ledger.month(entries, YearMonth(2026, 10)).feesMinor, 0);
  });

  test('a draw and repayment at the same instant applies the draw first', () {
    // Encoded the defect (D6): FulizaLedger put draws first by a rule of
    // its own, whatever order the messages came in, unlike the journal.
    // It now reads the walk's order, the journal's: here the draw's
    // message came first.
    final at = eat(2026, 10, 5);
    // At least a day's 1.00 charge, within the verified test list.
    final r = repay(at, kes(101), id: 2);
    final entries = [r, draw(at, kes(100), id: 1)];
    final ledger = FulizaLedger.of(entries, rules: verifiedTestRules);
    expect(ledger.month(entries, YearMonth(2026, 10)).feesMinor, kes(1));
    expect(ledger.principalOf(r), kes(100));
  });

  test('ignores other entries and gives zero fee for them', () {
    final other = entry(at: eat(2026, 10, 5), amount: kes(100));
    expect(FulizaLedger.of([other]).feeOf(other), 0);
    expect(FulizaLedger.of([other]).chargesWith(other), 0);
  });

  test('totals split repayments into fee and debt repayment', () {
    final entries = [
      draw(eat(2026, 9, 28), kes(1000)),
      repay(eat(2026, 10, 2), kes(1015)),
      draw(eat(2026, 10, 10), kes(300)),
      repay(eat(2026, 10, 12), kes(303)),
    ];
    final totals = LedgerTotals.of(
      entries,
      from: YearMonth(2026, 10).startInstant,
      to: YearMonth(2026, 10).endInstant,
    );
    // Encoded the defect (D2, D8): the 15 and 3 the repayments paid beyond
    // the draws counted as fees (18) by an unverified 1%-a-day rule.
    // Owner decision (23 Dec 2026, D2/D8): Safaricom's tariff now explains
    // part. 1,000 owed from 28 Sep: 29 and 30 Sep and 1 Oct are free, 2 Oct
    // costs 6.00, so 6 of the 15 is a fee and 9 stays unexplained. 300
    // owed from 10 Oct: 11 and 12 Oct are free, so none of the 3 is.
    expect(totals.feesMinor, kes(6));
    expect(totals.debtRepaymentMinor, kes(1300));
    expect(totals.borrowingMinor, kes(300));
    expect(totals.spendingMinor, 0);
    expect(totals.incomeMinor, 0);
  });
}
