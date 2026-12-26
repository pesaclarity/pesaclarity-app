import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/budget/safe_to_spend.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  // Thursday 22 October 2026: ten days left in the month, today included.
  final thursday = CalendarDate(2026, 10, 22);

  group('safe to spend is capped by money on hand', () {
    test('budget 30,000 left, 500 on hand, no goals: 50 a day', () {
      final result = SafeToSpend.calculate(
        budgetMinor: 3000000,
        entries: const [],
        today: thursday,
        onHandMinor: 50000,
      );
      expect(result.weekdaysLeft + result.weekendDaysLeft, 10);
      expect(result.weekdayLimitMinor, 5000);
      expect(result.weekendLimitMinor, 5000);
      expect(result.leftTodayMinor, 5000);
      // The budget itself is not changed by the cap.
      expect(result.leftThisMonthMinor, 3000000);
    });

    // The app shows no monthly figure while On hand is unknown (audit SB-2,
    // safeToSpendTodayProvider); the calculation alone still allows it.
    test('unknown on hand is not zero: the budget alone sets the limit', () {
      final result = SafeToSpend.calculate(
        budgetMinor: 3000000,
        entries: const [],
        today: thursday,
      );
      expect(result.onHandMinor, isNull);
      expect(result.nothingOnHand, isFalse);
      expect(result.weekdayLimitMinor, 300000);
      expect(result.leftTodayMinor, 300000);
    });

    test('more on hand than the budget left: the budget sets the limit', () {
      final result = SafeToSpend.calculate(
        budgetMinor: 3000000,
        entries: const [],
        today: thursday,
        onHandMinor: 10000000,
      );
      expect(result.weekdayLimitMinor, 300000);
    });

    test('nothing on hand: nothing safe to spend', () {
      final result = SafeToSpend.calculate(
        budgetMinor: 3000000,
        entries: const [],
        today: thursday,
        onHandMinor: -20000,
      );
      expect(result.weekdayLimitMinor, 0);
      expect(result.leftTodayMinor, 0);
      expect(result.nothingOnHand, isTrue);
    });
  });
}
