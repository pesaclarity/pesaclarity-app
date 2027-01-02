import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/enums.dart';
import 'package:pesaclarity/src/domain/ledger/ledger_entry.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';
import 'package:pesaclarity/src/domain/wrapped/money_type.dart';
import 'package:pesaclarity/src/domain/wrapped/year_review.dart';
import 'package:pesaclarity/src/features/wrapped/presentation/wrapped_cards.dart';

import '../../helpers/wrap_ledger.dart';

var _id = 0;

LedgerEntry _e(
  CalendarDate day,
  int shillings, {
  required TransactionKind kind,
  bool inflow = false,
  String? payee,
  CategoryType? type,
  int? transferAccount,
  LeakType leak = LeakType.none,
  bool reversedPair = false,
}) => LedgerEntry(
  id: ++_id,
  accountId: 1,
  occurredAt: day.startInstant.add(const Duration(hours: 10)),
  amountMinor: shillings * 100,
  direction: inflow
      ? TransactionDirection.inflow
      : TransactionDirection.outflow,
  kind: kind,
  payeeName: payee,
  payeeId: payee?.hashCode,
  categoryType: type,
  transferAccountId: transferAccount,
  leakType: leak,
  reversedPair: reversedPair,
);

Iterable<CalendarDate> _days(int year) sync* {
  for (
    var d = CalendarDate(year, 1, 1);
    d.isBefore(CalendarDate(year + 1, 1, 1));
    d = d.addDays(1)
  ) {
    yield d;
  }
}

/// A synthetic 2025: three M-Pesa receipts a day from people (no payee
/// named yet), four salary credits, own-account transfers both ways, Fuliza
/// draws, savings moves and a reversal. Spending on weekdays and money sent
/// home monthly.
List<LedgerEntry> _year2025() => [
  for (final d in _days(2025)) ...[
    for (var i = 0; i < 3; i++)
      _e(d, 1000, kind: TransactionKind.received, inflow: true),
    if (d.weekday <= 5)
      _e(d, 2500, kind: TransactionKind.till, type: CategoryType.expense),
  ],
  for (final m in [3, 6, 9, 12])
    _e(
      CalendarDate(2025, m, 25),
      50000,
      kind: TransactionKind.received,
      inflow: true,
      payee: 'Employer',
      type: CategoryType.income,
    ),
  for (var m = 1; m <= 12; m++) ...[
    // Own accounts: bank to M-Pesa and back.
    _e(
      CalendarDate(2025, m, 10),
      100000,
      kind: TransactionKind.bank,
      inflow: true,
      transferAccount: 2,
    ),
    _e(
      CalendarDate(2025, m, 11),
      100000,
      kind: TransactionKind.bank,
      transferAccount: 2,
    ),
    _e(
      CalendarDate(2025, m, 12),
      5000,
      kind: TransactionKind.fulizaDraw,
      inflow: true,
    ),
    // Into M-Shwari, and some of it back out.
    _e(
      CalendarDate(2025, m, 15),
      20000,
      kind: TransactionKind.paybill,
      payee: 'M-Shwari',
      type: CategoryType.savings,
    ),
    _e(
      CalendarDate(2025, m, 16),
      10000,
      kind: TransactionKind.received,
      inflow: true,
      payee: 'M-Shwari',
      type: CategoryType.savings,
    ),
    _e(
      CalendarDate(2025, m, 5),
      10000,
      kind: TransactionKind.sent,
      payee: 'Brother',
      type: CategoryType.expense,
      leak: LeakType.family,
    ),
  ],
  _e(
    CalendarDate(2025, 7, 7),
    2000,
    kind: TransactionKind.reversal,
    inflow: true,
  ),
  // A December spike, so the months are not all alike.
  _e(
    CalendarDate(2025, 12, 20),
    60000,
    kind: TransactionKind.till,
    type: CategoryType.expense,
  ),
  // A payment and the reversal that took it back: together, nothing.
  _e(
    CalendarDate(2025, 8, 8),
    30000,
    kind: TransactionKind.till,
    reversedPair: true,
  ),
  _e(
    CalendarDate(2025, 8, 8),
    30000,
    kind: TransactionKind.reversal,
    inflow: true,
    reversedPair: true,
  ),
];

YearReview _review(List<LedgerEntry> entries) =>
    wrapReview(entries, year: 2025, today: CalendarDate(2026, 12, 7));

// Owner's brief (30 Dec 2026): Wrapped follows the shared ledger rules, so
// "kept" (money in less money out, as a share) is gone. Net cash flow and
// the savings rate are worked out apart, as Home and the Financial Health
// Index work them out. The figures below are worked by hand from the
// records above.
void main() {
  test('a year of receipts from people: money received, net cash flow and '
      'savings rate', () {
    final r = _review(_year2025());
    final f = r.now;
    // Money received, as Home counts it: income, 4 x 50,000 = 200,000, and
    // receipts nobody filed yet, 365 x 3 x 1,000 = 1,095,000. Fuliza draws
    // (12 x 5,000) are borrowing; money back from M-Shwari comes out of
    // savings; own-account moves and the reversed pair are left out.
    expect(f.incomeMinor, 200000 * 100);
    expect(f.notSortedMinor, 1095000 * 100);
    expect(f.moneyInMinor, (200000 + 1095000) * 100);
    expect(f.borrowedMinor, 12 * 5000 * 100);
    // Money out: 261 weekdays x 2,500 (2025 starts on a Wednesday: 52
    // weeks and a Wednesday), 12 x 10,000 sent home and a 60,000 spike,
    // less the 2,000 reversal: 652,500 + 120,000 + 60,000 - 2,000 =
    // 830,500. Savings are not money out.
    expect(f.moneyOutMinor, 830500 * 100);
    // Net cash flow: 1,295,000 - 830,500 = 464,500.
    expect(f.netCashFlowMinor, 464500 * 100);
    // Into savings, net: 12 x 20,000 in, 12 x 10,000 back = 120,000.
    // Savings rate: 120,000 / 200,000 income = 60%.
    expect(f.savedMinor, 120000 * 100);
    expect(f.savingsRatePercent, 60);
    expect(f.pattern.savedShare, closeTo(0.6, 1e-9));
    expect(f.moneyType.type, MoneyType.steadySaver);

    final moneyIn = moneyInCard(r).summary;
    expect(moneyIn, contains('KES 1,295,000'));
    expect(moneyIn, contains('Unclassified transactions KES 1,095,000'));
    expect(moneyIn, isNot(contains('kept')));
    final flow = cashFlowCard(r).summary;
    // HX-60: Personal's card is the income and spending balance.
    expect(flow, contains('Income and spending balance +KES 464,500'));
    expect(flow, isNot(contains('Net cash flow')));
    expect(flow, contains('Savings rate 60%'));
    final type = moneyTypeCard(r, open: true, onOpen: () {}).summary;
    expect(type, contains('The Steady Saver'));
    expect(type, contains('Just for fun'));

    for (final hidden in [true, false]) {
      final rows = Map.fromEntries(
        shareRows(r, hidden: hidden).map((x) => MapEntry(x.$1, x.$2)),
      );
      expect(rows['Savings rate'], hidden ? '••%' : '60%');
      expect(rows.containsKey('Kept'), isFalse);
      expect(rows['Big day'], endsWith('days'));
      // Salary comes four times a year from one employer, on the 25th of
      // each quarter: 92, 92 and 91 days apart, a steady payday every
      // 92 days (the middle gap).
      expect(f.payday, (sender: 'Employer', count: 4, gapDays: 92));
      // Spending passed each 50,000 after: 25 Mar to 15 Apr, 22 days;
      // 25 Jun to 17 Jul, 23 (the 2,000 reversal on 7 Jul takes a day
      // off); 25 Sep to 16 Oct, 22. (22 + 23 + 22) / 3 = 22.
      expect(f.daysLasted, 22);
      expect(rows['Pay lasted'], '22 days');
      expect(rows['Top person'], hidden ? 'a family member' : 'Brother');
      expect(rows.keys.where((k) => k.endsWith(' person')), ['Top person']);
    }
  });

  test('money nobody filed is money received, never income', () {
    final tagged = _review(_year2025()).now;
    final untagged = _review([
      for (final e in _year2025())
        e.transferAccountId != null
            ? e
            : _e(
                e.date,
                e.amountMinor ~/ 100,
                kind: e.kind,
                inflow: e.isInflow,
                reversedPair: e.reversedPair,
              ),
    ]).now;
    // Unfiled salary waits to be sorted (audit PF-01): money received is
    // unchanged, income is nil, so there is no savings rate.
    expect(untagged.incomeMinor, 0);
    expect(untagged.savingsRatePercent, isNull);
    // Unfiled, M-Shwari's 10,000 a month back counts as money received
    // too, and the 20,000 a month into it as money out:
    // in 1,295,000 + 12 x 10,000 = 1,415,000;
    // out 830,500 + 12 x 20,000 = 1,070,500.
    expect(tagged.moneyInMinor, 1295000 * 100);
    expect(untagged.moneyInMinor, 1415000 * 100);
    expect(untagged.moneyOutMinor, 1070500 * 100);
  });

  test('savings beyond the year\'s own money never make a Steady Saver', () {
    // Income 7,027; 365 x 300 = 109,500 spent; 12 x 10,000 = 120,000 into
    // M-Shwari. Savings rate 120,000 / 7,027 = 1,707.7%: shown as more
    // than the income recorded, never as a rate, and nothing was left
    // after money out to fund it (7,027 - 109,500 < 0).
    final r = _review([
      _e(
        CalendarDate(2025, 3, 1),
        7027,
        kind: TransactionKind.received,
        inflow: true,
        payee: 'Employer',
        type: CategoryType.income,
      ),
      for (final d in _days(2025))
        _e(d, 300, kind: TransactionKind.till, type: CategoryType.expense),
      for (var m = 1; m <= 12; m++)
        _e(
          CalendarDate(2025, m, 15),
          10000,
          kind: TransactionKind.paybill,
          payee: 'M-Shwari',
          type: CategoryType.savings,
        ),
    ]);
    expect(r.now.savingsRatePercent, 1708);
    expect(r.now.netCashFlowMinor, (7027 - 109500) * 100);
    expect(r.now.pattern.savedShare, 0);
    final pick = r.now.moneyType;
    expect(pick.type, isNot(MoneyType.steadySaver));
    expect(pick.nearMiss, isNot(MoneyType.steadySaver));
    expect(cashFlowCard(r).summary, contains('more than the KES 7,027'));
    // Owner decision 2027-01-02: missing income is not the only reason
    // savings can pass income; the copy names the likely causes.
    expect(
      cashFlowCard(r).summary,
      contains(
        'It may have come from earlier balances, borrowed money or income '
        'not yet sorted.',
      ),
    );
    expect(cashFlowCard(r).summary, isNot(contains('some income may not')));
    expect(
      shareRows(r, hidden: false).map((x) => x.$1),
      isNot(contains('Savings rate')),
    );
  });

  test('nothing in shows no savings rate anywhere', () {
    final r = _review([
      for (final d in _days(2025).take(40))
        _e(d, 300, kind: TransactionKind.till, type: CategoryType.expense),
    ]);
    expect(r.now.savingsRatePercent, isNull);
    expect(cashFlowCard(r).summary, isNot(contains('Savings rate')));
    expect(
      shareRows(r, hidden: false).map((x) => x.$1),
      isNot(contains('Savings rate')),
    );
  });
}
