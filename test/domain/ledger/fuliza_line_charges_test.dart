// Phase 1, FZ-3 (screen 8): what of the Fuliza owed on a line was drawn,
// the charges M-Pesa's messages show (confirmed), and daily charges since
// the last message (estimated, never in what is owed). Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/ledger/fuliza_debt.dart';
import 'package:pesaclarity/src/domain/time/calendar.dart';

import '../../helpers/fuliza_audit.dart' as h;

void main() {
  final drawn = [
    h.msg(1, h.eat(2026, 11, 3, 9), h.kes(1000), balance: 0),
    h.draw(
      2,
      h.eat(2026, 11, 3, 9, 0, 20),
      h.kes(1000),
      h.kes(10),
      owed: h.kes(1010),
    ),
  ];

  test('a draw of 1,000 with a 10 fee: drawn 1,000, charges 10', () {
    final debt = FulizaDebt.of(drawn);
    expect(debt.owedMinor, h.kes(1010));
    expect(debt.chargesConfirmedMinor, h.kes(10));
    expect(debt.drawnMinor, h.kes(1000));
  });

  test('daily charges shown by the next figure are confirmed', () {
    final debt = FulizaDebt.of([
      ...drawn,
      h.msg(3, h.eat(2026, 11, 6, 9), h.kes(200), balance: 0),
      h.draw(
        4,
        h.eat(2026, 11, 6, 9, 0, 20),
        h.kes(200),
        h.kes(2),
        owed: h.kes(1242),
      ),
    ]);
    // 1,010 + 200 + 2 = 1,212 worked out; 1,242 printed: 30 in daily
    // charges over the three days, within the 2022 tariff.
    expect(debt.owedMinor, h.kes(1242));
    expect(debt.chargesConfirmedMinor, h.kes(42));
    expect(debt.drawnMinor, h.kes(1200));
  });

  test('daily charges since the last message are an estimate, not owed', () {
    final debt = FulizaDebt.of(drawn);
    final estimate = debt.chargesEstimatedTo(CalendarDate(2026, 11, 10));
    expect(estimate, greaterThan(0));
    expect(debt.owedMinor, h.kes(1010));
    expect(debt.chargesEstimatedTo(CalendarDate(2026, 11, 3)), 0);
  });

  test('after a repayment clears it, nothing is owed or charged', () {
    final debt = FulizaDebt.of([
      ...drawn,
      h.repayment(3, h.eat(2026, 11, 8, 9), h.kes(1010), owed: 0),
    ]);
    expect(debt.owedMinor, 0);
    expect(debt.chargesConfirmedMinor, 0);
    expect(debt.drawnMinor, isNull);
    expect(debt.chargesEstimatedTo(CalendarDate(2026, 11, 20)), 0);
  });

  test('owed set otherwise than by figures leaves drawn unsaid', () {
    final debt = FulizaDebt.of(drawn).withOwed(h.kes(800));
    expect(debt.drawnMinor, isNull);
  });
}
