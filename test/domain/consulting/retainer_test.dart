import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/consulting/retainer.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

void main() {
  test('at current pace: half the budget in 30 days runs out in 30 more', () {
    expect(
      budgetRunsOut(
        budgetMinor: 120000000,
        usedMinor: 60000000,
        since: CalendarDate(2026, 11, 1),
        today: CalendarDate(2026, 12, 1),
      ),
      CalendarDate(2026, 12, 31),
    );
  });

  test('a part day is rounded up; nothing billed gives no pace; a used '
      'budget is used today', () {
    expect(
      budgetRunsOut(
        budgetMinor: 1000,
        usedMinor: 300,
        since: CalendarDate(2026, 12, 1),
        today: CalendarDate(2026, 12, 4),
      ),
      // 700 left at 100 a day: 7 days.
      CalendarDate(2026, 12, 11),
    );
    expect(
      budgetRunsOut(
        budgetMinor: 1000,
        usedMinor: 333,
        since: CalendarDate(2026, 12, 1),
        today: CalendarDate(2026, 12, 2),
      ),
      // 667 left at 333 a day: 2.003 days, so 3.
      CalendarDate(2026, 12, 5),
    );
    expect(
      budgetRunsOut(
        budgetMinor: 1000,
        usedMinor: 0,
        since: CalendarDate(2026, 12, 1),
        today: CalendarDate(2026, 12, 9),
      ),
      isNull,
    );
    expect(
      budgetRunsOut(
        budgetMinor: 1000,
        usedMinor: 1000,
        since: CalendarDate(2026, 12, 1),
        today: CalendarDate(2026, 12, 9),
      ),
      CalendarDate(2026, 12, 9),
    );
  });

  test('status comes from the invoice', () {
    expect(retainerStatus(hasInvoice: false), RetainerStatus.planned);
    expect(
      retainerStatus(hasInvoice: true, totalMinor: 150000, paidMinor: 100000),
      RetainerStatus.sent,
    );
    expect(
      retainerStatus(hasInvoice: true, totalMinor: 150000, paidMinor: 150000),
      RetainerStatus.paid,
    );
  });
}
