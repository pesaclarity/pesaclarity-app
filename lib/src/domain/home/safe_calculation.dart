import '../budget/safe_to_spend.dart';
import '../budget/until_next_money.dart';
import '../budget/usual_spending_safe.dart';

/// Which records a calculation line is made of, so the screen can open
/// them.
enum CalcSource { onHand, bills, setAside, spent, budget, result }

/// One line of Safe to spend's calculation, as Home worked it out.
class CalcLine {
  const CalcLine(this.label, this.minor, {required this.source, this.op = ''});

  /// "−", "=", "÷" or "" for the first line.
  final String op;
  final String label;

  /// The amount, or the number of days for a "÷" line.
  final int minor;
  final CalcSource source;
}

/// The lines behind today's figure for a plan until the next money
/// ([UntilNextMoney]): on hand, less bills, the buffer and protected
/// spending, over the days left. The last line is the daily amount Home
/// shows; when it was pinned or capped by a usual day, [note] says so.
({List<CalcLine> lines, String? note}) untilNextLines(UntilNextMoney u) {
  final usable =
      (u.onHandMinor < 0 ? 0 : u.onHandMinor) -
      u.billsMinor -
      u.bufferMinor -
      u.protectedMinor;
  return (
    lines: [
      CalcLine('On hand', u.onHandMinor, source: CalcSource.onHand),
      if (u.billsMinor > 0)
        CalcLine(
          'Bills before next money (${u.bills.length})',
          u.billsMinor,
          op: '−',
          source: CalcSource.bills,
        ),
      if (u.bufferMinor > 0)
        CalcLine(
          'Buffer ($nextMoneyBufferPercent%)',
          u.bufferMinor,
          op: '−',
          source: CalcSource.setAside,
        ),
      if (u.protectedMinor > 0)
        CalcLine(
          'Protected spending',
          u.protectedMinor,
          op: '−',
          source: CalcSource.setAside,
        ),
      CalcLine(
        'Left until next money',
        usable < 0 ? 0 : usable,
        op: '=',
        source: CalcSource.result,
      ),
      CalcLine('Days', u.days, op: '÷', source: CalcSource.result),
      CalcLine(
        'Daily amount',
        u.dailyMinor,
        op: '=',
        source: CalcSource.result,
      ),
    ],
    note: u.pinHeldDown
        ? 'Held to what the money allows, below the amount you chose.'
        : u.pinned
        ? 'Daily amount chosen by you.'
        : u.fromUsualDay
        ? 'Capped at what a day like today usually costs.'
        : null,
  );
}

/// The lines behind today's figure from usual spending
/// ([UsualSpendingSafe]): the usual day, held to On hand when that is less,
/// less today's spending.
List<CalcLine> usualLines(UsualSpendingSafe u) => [
  CalcLine(
    'Usual day (${u.days}-day average)',
    u.usualDayMinor,
    source: CalcSource.spent,
  ),
  if (u.capped)
    CalcLine(
      u.billsMinor > 0 ? 'Capped at On hand less bills' : 'Capped at On hand',
      u.freeMinor,
      source: CalcSource.onHand,
    ),
  CalcLine('Spent today', u.spentTodayMinor, op: '−', source: CalcSource.spent),
  CalcLine('Left today', u.leftTodayMinor, op: '=', source: CalcSource.result),
];

/// The lines behind today's figure on a monthly plan ([SafeToSpend]):
/// the period's budget, less what was spent before today, held to On hand
/// less the bills when that is less, then today's limit and what is left
/// of it.
List<CalcLine> monthlyLines(SafeToSpend s) => [
  CalcLine('Budget for the period', s.budgetMinor, source: CalcSource.budget),
  CalcLine(
    'Spent before today',
    s.spentBeforeTodayMinor,
    op: '−',
    source: CalcSource.spent,
  ),
  // Held to On hand less the bills still to pay (audit SB-1).
  if (s.capped)
    CalcLine(
      s.billsMinor > 0 ? 'Capped at On hand less bills' : 'Capped at On hand',
      s.capMinor!,
      source: CalcSource.onHand,
    ),
  CalcLine(
    "Today's limit",
    s.todayLimitMinor,
    op: '=',
    source: CalcSource.result,
  ),
  CalcLine('Spent today', s.spentTodayMinor, op: '−', source: CalcSource.spent),
  CalcLine('Left today', s.leftTodayMinor, op: '=', source: CalcSource.result),
];
