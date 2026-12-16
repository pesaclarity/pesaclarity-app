import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/budget/until_next_money.dart';
import 'package:pesaclarity/src/domain/home/safe_calculation.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../fixtures.dart';

void main() {
  test('the calculation shows on hand less bills and buffer over the days, '
      'ending on the daily amount Home shows', () {
    final u = UntilNextMoney(
      today: CalendarDate(2026, 12, 16),
      basis: NextMoneyBasis.rhythm,
      onHandMinor: kes(24150),
      billsMinor: kes(6500),
      bufferMinor: kes(1000),
      days: 9,
      dailyMinor: kes(1850),
      spentTodayMinor: 0,
    );
    final r = untilNextLines(u);
    expect(
      [for (final l in r.lines) l.label],
      [
        'On hand',
        'Bills before next money (0)',
        'Buffer (10%)',
        'Left until next money',
        'Days',
        'Daily amount',
      ],
    );
    expect(r.lines[3].minor, kes(16650));
    expect(r.lines[4].minor, 9);
    expect(r.lines.last.minor, u.dailyMinor);
    expect(r.note, isNull);
  });
}
