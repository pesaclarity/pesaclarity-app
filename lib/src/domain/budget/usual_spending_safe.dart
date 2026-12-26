import '../../core/money/money.dart';
import '../ledger/ledger_entry.dart';
import '../time/calendar.dart';
import 'safe_to_spend.dart';

/// Days of history a usual day is worked out over, at most.
const usualSpendingDays = 30;

/// Fewer days of history than this give no usual day.
const usualSpendingMinDays = 7;

/// Safe to spend for someone with no day-to-day budget (owner's decision,
/// 25 December 2026): what a usual day costs them, never more than they
/// can spend once the bills due before the next money are set aside, less
/// what they spent today.
class UsualSpendingSafe {
  const UsualSpendingSafe({
    required this.usualDayMinor,
    required this.days,
    required this.onHandMinor,
    required this.spentTodayMinor,
    this.billsMinor = 0,
  });

  /// Day-to-day spending over the last [days] complete days, divided by
  /// them; days with no spending count as zero.
  final int usualDayMinor;

  /// How many complete days [usualDayMinor] is worked out over: up to
  /// [usualSpendingDays], fewer when the history is shorter.
  final int days;

  /// What the person can spend ([OnHand.spendableMinor]).
  final int onHandMinor;

  /// Day-to-day spending so far today.
  final int spentTodayMinor;

  /// Bills still to pay before the next money, set aside first (the bills
  /// Until next money sets aside).
  final int billsMinor;

  /// On hand is below zero: nothing is safe to spend.
  bool get belowZero => onHandMinor < 0;

  /// What On hand leaves once the bills are set aside; never below zero.
  int get freeMinor {
    final free = onHandMinor - billsMinor;
    return free < 0 ? 0 : free;
  }

  /// The usual day was more than [freeMinor], so today is held to it.
  bool get capped => !belowZero && freeMinor < usualDayMinor;

  /// Today's amount before today's spending.
  int get dayMinor => belowZero ? 0 : (capped ? freeMinor : usualDayMinor);

  /// What is left of today's amount; never below zero.
  int get leftTodayMinor {
    final left = dayMinor - spentTodayMinor;
    return left < 0 ? 0 : left;
  }

  /// Works out today's figure from [entries] (at least the
  /// [usualSpendingDays] before [today], and today). Null with no On hand,
  /// fewer than [usualSpendingMinDays] days of history, or no day-to-day
  /// spending in them. The history starts at the first of [entries].
  static UsualSpendingSafe? calculate({
    required Iterable<LedgerEntry> entries,
    required CalendarDate today,
    required int? onHandMinor,
    int billsMinor = 0,
    String? currency,
  }) {
    if (onHandMinor == null) return null;
    currency ??= BaseCurrency.code;
    CalendarDate? first;
    for (final e in entries) {
      if (first == null || e.date.isBefore(first)) first = e.date;
    }
    if (first == null) return null;
    final history = first.daysUntil(today);
    final days = history > usualSpendingDays ? usualSpendingDays : history;
    if (days < usualSpendingMinDays) return null;

    final from = today.addDays(-days);
    var spent = 0;
    var spentToday = 0;
    for (final e in entries) {
      if (e.currency != currency) continue;
      final amount = dayToDaySpendOf(e);
      if (e.date == today) {
        spentToday += amount;
      } else if (!e.date.isBefore(from) && e.date.isBefore(today)) {
        spent += amount;
      }
    }
    if (spent <= 0) return null;
    return UsualSpendingSafe(
      usualDayMinor: spent ~/ days,
      days: days,
      onHandMinor: onHandMinor,
      spentTodayMinor: spentToday < 0 ? 0 : spentToday,
      billsMinor: billsMinor,
    );
  }
}
