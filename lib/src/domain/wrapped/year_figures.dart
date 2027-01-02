import 'dart:math' as math;

import '../books/journal_balances.dart';
import '../enums.dart';
import '../income/income_pattern.dart';
import '../income/payday.dart';
import '../ledger/ledger_entry.dart';
import '../ledger/ledger_role.dart';
import '../ledger/ledger_totals.dart';
import '../time/calendar.dart';
import 'money_type.dart';
import 'year_ledger.dart';

/// A place or person money went to often, with a name that gives nothing
/// away for sharing.
typedef YearPayee = ({String name, String generic, int count, int amountMinor});

/// The pay the year's paydays were: who it came from (for the screen, never
/// shared), how many times and how many days apart.
typedef YearPayday = ({String sender, int count, int gapDays});

/// The money of one stretch of a year, from [from] up to (not including)
/// [to].
///
/// Every money figure comes from the shared query layer ([YearLedger],
/// `LedgerQueries`), so for the same space, currency and days it is the
/// figure Home, Activity, Insights, Health and the reports show: money
/// received is Home's money in, money out is Home's money out, income,
/// savings, borrowing and debt repaid are their totals. Own transfers,
/// borrowing, refunds and balance corrections are never money received;
/// savings and the principal of a repayment are never money out; fees and
/// Fuliza charges are financial costs. Records in another currency with no
/// rate count in no figure (owner's brief of 30 December 2026, superseding
/// the #588 ledger-level rule, DB-24).
///
/// The records themselves (split payments by their parts) say only where
/// money went (places and people), on which days, and how the year's money
/// looked for the spending personality.
class YearFigures {
  const YearFigures({
    required this.ledger,
    required this.coverage,
    required this.transactions,
    required this.places,
    required this.people,
    required this.fulizaDraws,
    required this.noRecordedSpendDays,
    required this.longestRun,
    required this.longestRunStart,
    required this.payday,
    required this.daysLasted,
    required this.cashWithdrawnMinor,
    required this.pattern,
  });

  /// The stretch's figures from [ledger], over the days [coverage] reads,
  /// and its [entries] (split payments by their parts) for places, people
  /// and the spending personality. [journal] is the space's, so a payment
  /// counts what it posted as spending. [businessIncomeMinor] is what the
  /// person's business spaces earned over the same days, each by its own
  /// books; [categoryKeys] are the categories' keys by id, for the names
  /// that give nothing away.
  factory YearFigures.of(
    Iterable<LedgerEntry> entries, {
    required YearLedger ledger,
    required YearCoverage coverage,
    JournalBalances? journal,
    int businessIncomeMinor = 0,
    Map<int, String> categoryKeys = const {},
  }) {
    final from = coverage.from;
    final to = coverage.to;
    final places = <String, _Tally>{};
    final people = <String, _Tally>{};
    final arrivals = <LedgerEntry>[];
    var count = 0, draws = 0, family = 0, bills = 0, cash = 0;
    for (final e in entries) {
      if (e.isBalanceRecord) continue;
      final date = e.date;
      if (date.isBefore(from) || !date.isBefore(to)) continue;
      // A split payment is one transaction, however many parts it has.
      if ((e.splitIndex ?? 0) == 0) count++;
      if (e.currency != ledger.currency) continue;
      if (e.kind == TransactionKind.fulizaDraw && countsInTotals(e)) draws++;
      if (isMoneyArrived(e) && e.amountMinor > 0) arrivals.add(e);
      if (e.kind == TransactionKind.withdrawal &&
          e.isOutflow &&
          !cancelsOut(e) &&
          roleOf(e) != LedgerRole.lending) {
        cash += e.amountMinor;
      }
      final spent = postedSpendingOf(e, journal);
      if (spent <= 0 || !e.isOutflow) continue;
      if (e.kind == TransactionKind.paybill) bills += spent;
      final name = e.payeeName ?? e.counterpartyName;
      final key = categoryKeys[e.categoryId];
      final isFamily = e.leakType == LeakType.family || key == 'family_support';
      if (e.kind == TransactionKind.sent && isFamily) family += spent;
      if (name == null || name.trim().isEmpty) continue;
      if (e.kind == TransactionKind.sent) {
        people
            .putIfAbsent(name, () => _Tally(_personWord(e.leakType, isFamily)))
            .add(spent);
      } else {
        places.putIfAbsent(name, () => _Tally(_placeWord(key))).add(spent);
      }
    }
    final quiet = _quietDays(ledger.dailyOutMinor, coverage);
    final payday = _paydays(arrivals);
    final out = ledger.moneyOutMinor;
    final weekday = _weekdays(ledger.dailyOutMinor);
    final dailyTotal = weekday.fold(0, (s, v) => s + v);
    final months = [
      for (final t in ledger.months.values)
        if (t.spendingMinor + t.feesMinor > 0) t.spendingMinor + t.feesMinor,
    ];
    double share(int part, int whole) =>
        whole <= 0 ? 0 : (part / whole).clamp(0.0, 1.0);
    final income = ledger.totals.incomeMinor;
    return YearFigures(
      ledger: ledger,
      coverage: coverage,
      transactions: count,
      places: _top(places),
      people: _top(people),
      fulizaDraws: draws,
      noRecordedSpendDays: quiet.days,
      longestRun: quiet.run,
      longestRunStart: quiet.start,
      payday: payday?.payday,
      daysLasted: payday == null
          ? null
          : _daysLasted(payday.days, ledger.dailyOutMinor),
      cashWithdrawnMinor: cash,
      pattern: (
        familyShare: share(family, out),
        billShare: share(bills, out),
        // Only what the year's own money could have funded: savings beyond
        // what was left after money out came from money the records never
        // saw, and a personality is never read from that.
        savedShare: share(
          math.min(
            ledger.totals.savingMinor,
            math.max(0, ledger.totals.moneyInMinor - ledger.moneyOutMinor),
          ),
          income,
        ),
        weekendShare: share(weekday[5] + weekday[6], dailyTotal),
        cashShare: share(cash, out + cash),
        businessShare: share(businessIncomeMinor, income + businessIncomeMinor),
        monthlySpread: _spread(months),
      ),
    );
  }

  /// The shared query layer's figures for the stretch.
  final YearLedger ledger;

  /// What the records cover of the stretch.
  final YearCoverage coverage;

  final int transactions;

  /// Up to five places spent at most, by amount.
  final List<YearPayee> places;

  /// Up to five people sent most, by amount.
  final List<YearPayee> people;

  /// Times Fuliza lent money.
  final int fulizaDraws;

  /// Days the records cover with no spending recorded, and the longest run
  /// of them. Never "no-spend days": a record that never reached the app
  /// looks just like a day without spending.
  final int noRecordedSpendDays;
  final int longestRun;
  final CalendarDate? longestRunStart;

  /// The regular pay the paydays are; null when no income kept a rhythm.
  final YearPayday? payday;

  /// How many days, on average, spending took to pass each pay; null
  /// without two paydays.
  final int? daysLasted;

  /// Cash taken out at agents and ATMs: the person's own money moving into
  /// their hand, not spending.
  final int cashWithdrawnMinor;
  final MoneyPattern pattern;

  CalendarDate get from => coverage.from;
  CalendarDate get to => coverage.to;
  String get currency => ledger.currency;
  LedgerTotals get totals => ledger.totals;

  /// Money received: income and money from people not named yet, Home's
  /// money in. Borrowing, own transfers and refunds are not in it.
  int get moneyInMinor => totals.moneyInMinor;

  /// Income: what was earned, net of money sent back.
  int get incomeMinor => totals.incomeMinor;

  /// Money received from people not named yet: not income until sorted.
  int get notSortedMinor => totals.awaitingPayeeMinor;

  /// Money borrowed: Fuliza draws, loans. Owed back, never money received.
  int get borrowedMinor => totals.borrowingMinor;

  /// Debt paid off: the principal of repayments, never money out.
  int get debtRepaidMinor => totals.debtRepaymentMinor;

  /// Spending, net of refunds, as Home counts it
  /// ([LedgerTotals.spendingMinor]): fees, loan interest, tax, savings and
  /// debt repaid are not in it.
  int get spendingMinor => totals.spendingMinor;

  /// Money out: spending and financial costs (fees, charges and loan
  /// interest), Home's money out, read from the shared query layer
  /// ([YearLedger.moneyOutMinor]).
  int get moneyOutMinor => ledger.moneyOutMinor;

  /// Put into savings, less what came back out of them.
  int get savedMinor => totals.savingMinor;
  int get taxMinor => totals.taxMinor;

  /// The income and spending balance: money received less money out
  /// (spending and fees), as Home's difference. Savings, debt repaid and
  /// tax are shown apart, never in it.
  int get netCashFlowMinor => moneyInMinor - moneyOutMinor;

  /// Savings rate: of income, the part put into savings, in whole percent
  /// (as the Financial Health Index's savings rate reads it). Below zero
  /// when more came out of savings than went in; null without income.
  int? get savingsRatePercent =>
      incomeMinor <= 0 ? null : (savedMinor * 100 / incomeMinor).round();

  /// Financial costs: every fee and charge, and loan interest.
  int get financialCostsMinor => ledger.financialCostsMinor;

  /// Spent in each month, January first: money out as Home counts each
  /// month.
  List<int> get monthlyOutMinor => [
    for (var m = 1; m <= 12; m++)
      switch (ledger.months[YearMonth(from.year, m)]) {
        null => 0,
        final t => t.spendingMinor + t.feesMinor,
      },
  ];

  /// Money received in each month, January first.
  List<int> get monthlyInMinor => [
    for (var m = 1; m <= 12; m++)
      ledger.months[YearMonth(from.year, m)]?.moneyInMinor ?? 0,
  ];

  /// Spent on each weekday, Monday first, from the days' money out.
  List<int> get weekdayOutMinor => _weekdays(ledger.dailyOutMinor);

  MoneyTypePick get moneyType => pickMoneyType(pattern);

  /// Whether a spending personality says something: three months of
  /// spending at least.
  bool get hasPersonality => monthsSpent >= 3 && moneyOutMinor > 0;

  /// The month (1 to 12) spent most in; null when nothing was spent.
  int? get topMonth => _topOf(monthlyOutMinor);

  /// The month (1 to 12) the most money was received in; null with none.
  int? get topInMonth => _topOf(monthlyInMinor);

  /// The weekday (1 Monday to 7 Sunday) spent most on; null when nothing
  /// was spent.
  int? get topWeekday => _topOf(weekdayOutMinor);

  /// Months with any spending.
  int get monthsSpent => monthlyOutMinor.where((m) => m > 0).length;

  /// The quiz's three months, in calendar order: the month spent most in
  /// and the next two biggest; null with under three months of spending.
  List<int>? get quizMonths => _quizOf(monthlyOutMinor);

  /// As [quizMonths], for money received.
  List<int>? get quizInMonths => _quizOf(monthlyInMinor);
}

int? _topOf(List<int> values) {
  var best = 0;
  for (var i = 1; i < values.length; i++) {
    if (values[i] > values[best]) best = i;
  }
  return values.isNotEmpty && values[best] > 0 ? best + 1 : null;
}

List<int>? _quizOf(List<int> values) {
  if (values.where((v) => v > 0).length < 3) return null;
  final order = [for (var i = 1; i <= values.length; i++) i]
    ..sort((a, b) {
      final by = values[b - 1].compareTo(values[a - 1]);
      return by != 0 ? by : a.compareTo(b);
    });
  return order.take(3).toList()..sort();
}

List<int> _weekdays(Map<CalendarDate, int> daily) {
  final weekday = List.filled(7, 0);
  for (final MapEntry(:key, :value) in daily.entries) {
    weekday[key.weekday - 1] += value;
  }
  return weekday;
}

class _Tally {
  _Tally(this.generic);

  final String generic;
  var count = 0;
  var amountMinor = 0;

  void add(int minor) {
    count++;
    amountMinor += minor;
  }
}

List<YearPayee> _top(Map<String, _Tally> tallies) {
  final list = tallies.entries.toList()
    ..sort((a, b) {
      final by = b.value.amountMinor.compareTo(a.value.amountMinor);
      return by != 0 ? by : a.key.compareTo(b.key);
    });
  return [
    for (final MapEntry(:key, :value) in list.take(5))
      (
        name: key,
        generic: value.generic,
        count: value.count,
        amountMinor: value.amountMinor,
      ),
  ];
}

String _personWord(LeakType type, bool family) => family
    ? 'a family member'
    : type == LeakType.friends
    ? 'a friend'
    : 'someone close';

String _placeWord(String? categoryKey) => switch (categoryKey) {
  'groceries' => 'a supermarket',
  'eating_out' => 'a restaurant',
  'fuel' => 'a petrol station',
  'transport' => 'a ride',
  'rent' => 'the landlord',
  'utilities' => 'a utility',
  'airtime_data' => 'a network',
  'school_fees' => 'a school',
  'snacks' => 'a kiosk',
  'shopping' => 'a shop',
  'health' => 'a clinic',
  _ => 'a favourite spot',
};

/// Days the records cover with no money out recorded, and the longest run
/// of them. A day the records do not cover (before they begin, or in a
/// month with no record at all) ends a run and never counts.
({int days, int run, CalendarDate? start}) _quietDays(
  Map<CalendarDate, int> daily,
  YearCoverage coverage,
) {
  var days = 0, run = 0, best = 0;
  CalendarDate? start, bestStart;
  for (var d = coverage.from; d.isBefore(coverage.to); d = d.addDays(1)) {
    if (!coverage.covers(d) || (daily[d] ?? 0) > 0) {
      run = 0;
      continue;
    }
    days++;
    if (run == 0) start = d;
    run++;
    if (run > best) {
      best = run;
      bestStart = start;
    }
  }
  return (days: days, run: best, start: bestStart);
}

String? _sender(LedgerEntry e) =>
    e.payeeId?.toString() ??
    e.counterpartyValue ??
    e.counterpartyName ??
    e.payeeName;

/// The paydays: the arrivals of the regular income that kept a rhythm, by
/// the rule Home's payday learns by ([IncomePattern], [Payday]): one sender,
/// at least three arrivals, weekly or slower, steady gaps. Of several, the
/// one that paid the most. Null when no income kept a rhythm: the biggest
/// money in of a month is not a payday by itself.
({YearPayday payday, List<(CalendarDate, int)> days})? _paydays(
  List<LedgerEntry> arrivals,
) {
  final bySender = <String, Map<CalendarDate, int>>{};
  final names = <String, String>{};
  for (final e in arrivals) {
    final who = _sender(e);
    if (who == null) continue;
    final days = bySender.putIfAbsent(who, () => {});
    days[e.date] = (days[e.date] ?? 0) + e.amountMinor;
    names[who] = e.payeeName ?? e.counterpartyName ?? 'your pay';
  }
  ({YearPayday payday, List<(CalendarDate, int)> days})? best;
  var bestTotal = 0;
  for (final MapEntry(key: who, value: byDay) in bySender.entries) {
    if (byDay.length < incomePatternMinArrivals) continue;
    final days = byDay.keys.toList()..sort();
    final gaps = [
      for (var i = 1; i < days.length; i++) days[i - 1].daysUntil(days[i]),
    ];
    final typical = _median(gaps);
    final spread = _median([for (final g in gaps) (g - typical).abs()]);
    final steady =
        typical >= paydayMinGapDays && spread <= math.max(2, typical ~/ 4);
    if (!steady) continue;
    final total = byDay.values.fold(0, (s, v) => s + v);
    if (best == null || total > bestTotal) {
      bestTotal = total;
      best = (
        payday: (sender: names[who]!, count: days.length, gapDays: typical),
        days: [for (final d in days) (d, byDay[d]!)],
      );
    }
  }
  return best;
}

int _median(List<int> values) {
  final s = [...values]..sort();
  return s[s.length ~/ 2];
}

/// From each payday to the next, the days until money out since payday
/// passed that pay (the whole gap when it never did), on average.
int? _daysLasted(
  List<(CalendarDate, int)> paydays,
  Map<CalendarDate, int> daily,
) {
  if (paydays.length < 2) return null;
  var sum = 0;
  for (var i = 0; i + 1 < paydays.length; i++) {
    final (start, pay) = paydays[i];
    final end = paydays[i + 1].$1;
    var spent = 0, days = start.daysUntil(end);
    for (var d = start; d.isBefore(end); d = d.addDays(1)) {
      spent += daily[d] ?? 0;
      if (spent >= pay) {
        days = start.daysUntil(d) + 1;
        break;
      }
    }
    sum += days;
  }
  return (sum / (paydays.length - 1)).round();
}

double? _spread(List<int> months) {
  if (months.length < 3) return null;
  final mean = months.reduce((a, b) => a + b) / months.length;
  if (mean <= 0) return null;
  var squares = 0.0;
  for (final m in months) {
    squares += (m - mean) * (m - mean);
  }
  return math.sqrt(squares / months.length) / mean;
}
