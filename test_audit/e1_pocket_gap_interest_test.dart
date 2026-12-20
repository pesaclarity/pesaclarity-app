// E1: an unexplained positive gap between a typed savings balance and the
// records becomes interest income. Each test asserts the correct
// behaviour; a failure reproduces the defect. Synthetic data only.
import 'package:flutter_test/flutter_test.dart';
import 'package:pesaclarity/src/domain/savings/savings_pockets.dart';

import '../test/domain/fixtures.dart';

PocketFlow _in(DateTime at, int sh) => PocketFlow(at, kes(sh));
PocketFlow _out(DateTime at, int sh) => PocketFlow(at, -kes(sh));
PocketReading _typed(DateTime at, int sh) =>
    PocketReading(at: at, balanceMinor: kes(sh));

void main() {
  test('a deposit whose message was missed is not interest income', () {
    // Seen: 10,000 in on 1 Sep. Typed 10,000 on 15 Oct (exact).
    // A 5,000 deposit on 20 Oct produced no SMS. Real interest to 15 Nov
    // was 50. Typed 15,050 on 15 Nov.
    final pocket = settlePocket(
      flows: [_in(eat(2026, 9, 1), 10000)],
      readings: [
        _typed(eat(2026, 10, 15), 10000),
        _typed(eat(2026, 11, 15), 15050),
      ],
    );
    // Correct: the app cannot know how much of the 5,050 is interest; it
    // must not post more than a bounded/evidenced amount as income. At the
    // very least 5,000 (a whole missing deposit, 50% of the balance in a
    // month) must not be income.
    expect(
      pocket.interestMinor,
      lessThanOrEqualTo(kes(50)),
      reason: 'actual interest recognised: ${pocket.interestMinor / 100}',
    );
  });

  test('a withdrawal stamped a minute after the typed balance invents '
      'interest and an offsetting correction', () {
    final pocket = settlePocket(
      flows: [
        _in(eat(2026, 9, 1), 10000),
        // The savings app took 2,000 out at 09:00; the M-Pesa message that
        // records it is stamped 09:05.
        _out(eat(2026, 10, 10, 9, 5), 2000),
      ],
      readings: [
        _typed(eat(2026, 10, 1), 10000),
        // Typed at 09:02 from the savings app, which already shows 8,000.
        _typed(eat(2026, 10, 10, 9, 2), 8000),
        // A month later with 40 of real interest.
        _typed(eat(2026, 11, 10), 8040),
      ],
    );
    expect(
      pocket.interestMinor,
      kes(40),
      reason:
          'actual interest: ${pocket.interestMinor / 100}; '
          'corrections: ${pocket.otherChangesMinor / 100}',
    );
  });

  test('opposing gaps in two pockets of one update do not create income', () {
    // Pocket 1: the app filed a 500 deposit to pocket 1 that the person
    // made into pocket 2 (two pockets open, so "money in" landed in the
    // wrong one). Neither pocket earned anything.
    final settled = settleAccount(
      flows: {
        1: [_in(eat(2026, 9, 1), 1000), _in(eat(2026, 10, 5), 500)],
        2: [_in(eat(2026, 9, 1), 1000)],
      },
      readings: {
        1: [_typed(eat(2026, 9, 2), 1000), _typed(eat(2026, 11, 1), 1000)],
        2: [_typed(eat(2026, 9, 2), 1000), _typed(eat(2026, 11, 1), 1500)],
      },
    );
    final update = settled.updates.last;
    expect(update.changeMinor, 0, reason: 'account total did not change');
    expect(
      update.interestMinor,
      0,
      reason:
          'interest income posted: ${update.interestMinor / 100}, '
          'correction: ${update.correctionMinor / 100}',
    );
  });

  test('the first-balance 2%/month rule turns money that was there before '
      'into income', () {
    // Records start in Nov (the app was installed); 100,000 was paid in
    // on 1 Nov. The pocket really held 4,000 from before installation.
    // Typed 104,000 on 25 Dec (2 months by the 30-day rule).
    final pocket = settlePocket(
      flows: [_in(eat(2026, 11, 1), 100000)],
      readings: [_typed(eat(2026, 12, 25), 104000)],
    );
    // 4,000 is at or under 100,000 x 2% x 2 = 4,000, so it is income.
    expect(
      pocket.interestMinor,
      0,
      reason:
          'an unevidenced pre-existing balance became income '
          '(${pocket.interestMinor / 100})',
    );
  });
}
